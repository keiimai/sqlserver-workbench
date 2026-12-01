# --- 作業台の SQL 実行・CSV 登録・切り出し（../../README.md「使い方」）---

from __future__ import annotations

import csv
import hashlib
import os
import re
import shutil
import sys
import tempfile
from collections.abc import Sequence
from contextlib import closing
from pathlib import Path
from typing import Any

import yaml

from odbc import odbc_connect, odbc_query, odbc_server_version, odbc_settings
from odbc_output import contract_write_csv, odbc_now


# --- SQL を UTF-8 で読む。BOM を外し、改行を LF にそろえる（../../README.md「SQL のファイルを流す」）---
def workbench_read_text(path: str | Path) -> str:
    return _sql_text(_read_bytes(path))


def _read_bytes(path: str | Path) -> bytes:
    path = Path(path)
    if not path.is_file():
        raise FileNotFoundError(f"ファイルがありません: {path}")
    return path.read_bytes()


def _sql_text(data: bytes) -> str:
    return re.sub(r"\r\n?", "\n", data.decode("utf-8-sig"))


# --- SQL の引用部分とコメントを、行と文字の位置を保ったまま空白にする（../../README.md「SQL のファイルを流す」）---
def _sql_code(text: str) -> str:
    masked = list(text)
    quote = ""
    depth = 0
    line_comment = False
    start = 0
    escaped = -1

    def mask(end: int) -> None:
        masked[start:end] = re.sub(r"[^\n]", " ", text[start:end])

    for match in re.finditer(r"""--|/\*|\*/|['"\[\]]|\n""", text):
        token = match[0]
        pos = match.start()
        if line_comment:
            if token == "\n":
                mask(pos)
                line_comment = False
        elif quote:
            if token == quote and pos != escaped:
                if text[pos + 1 : pos + 2] == quote:
                    escaped = pos + 1
                else:
                    mask(match.end())
                    quote = ""
        elif depth:
            if token == "/*":
                depth += 1
            elif token == "*/":
                depth -= 1
                if not depth:
                    mask(match.end())
        elif token == "--":
            start, line_comment = pos, True
        elif token == "/*":
            start, depth = pos, 1
        elif token in ("'", '"', "["):
            start, quote = pos, "]" if token == "[" else token
    if quote or depth:
        raise ValueError("SQL の引用符かブロックコメントが閉じていません。")
    if line_comment:
        mask(len(text))
    return "".join(masked)


def _sql_tokens(code: str) -> list[str]:
    return re.findall(r"[\w@$#]+|[();]", code.upper())


# --- 引用符やコメントの外にある GO だけの行で SQL をバッチに分ける（../../README.md「SQL のファイルを流す」）---
def workbench_split_batches(text: str) -> list[str]:
    batches: list[str] = []
    current: list[str] = []
    for line, code in zip(text.split("\n"), _sql_code(text).split("\n"), strict=True):
        # 元の行と空白化した行を照合し、引用部分の中にある GO の行を区切りから外す。
        if line == code and re.fullmatch(r"\s*GO\s*", code, flags=re.IGNORECASE):
            batches.append("\n".join(current))
            current = []
        else:
            current.append(line)
    batches.append("\n".join(current))
    stripped = (batch.strip() for batch in batches)
    return [batch for batch in stripped if batch]


def _file_batches(path: str | Path) -> list[str]:
    batches = workbench_split_batches(workbench_read_text(path))
    if not batches:
        raise ValueError(f"SQL が空です: {path}")
    return batches


def _execute_batches(cursor: Any, batches: list[str]) -> None:
    for batch in batches:
        cursor.execute(batch)
        # バッチの残りの結果を最後まで進め、後続の文のエラーも次のバッチに移る前に受け取る。
        while cursor.nextset():
            pass


_TRANSACTION_TOKENS = set(
    "COMMIT ROLLBACK TRAN TRANSACTION IMPLICIT_TRANSACTIONS EXEC EXECUTE".split()
)
_NON_QUERY_TOKENS = _TRANSACTION_TOKENS | set(
    "ALTER BACKUP BEGIN BREAK BULK CHECKPOINT CLOSE CREATE DBCC DEALLOCATE DECLARE "
    "DELETE DENY DISABLE DROP ENABLE GOTO GRANT IF INSERT INTO KILL MERGE OPEN "
    "OPENQUERY OPENROWSET OPENDATASOURCE PRINT RAISERROR RECONFIGURE RESTORE RETURN "
    "REVERT REVOKE SAVE SET SHUTDOWN THROW TRUNCATE UPDATE UPDATETEXT USE WAITFOR WHILE "
    "WRITETEXT".split()
)


# --- 実行前に SELECT 1 文の形を検査する。CTE と集合演算を含められる（../../README.md「切り出す」）---
def _check_select(batch: str, path: str | Path) -> None:
    error = f"切り出しには、データを変更しない SELECT を 1 文だけ指定してください: {path}"
    code = _sql_code(batch).strip(" \t\r\n;")
    tokens = _sql_tokens(code)
    if (
        not tokens
        or tokens[0] not in {"SELECT", "WITH"}
        or ";" in tokens
        or _NON_QUERY_TOKENS.intersection(tokens)
        or re.search(r"\bNEXT\s+VALUE\s+FOR\b", code, re.IGNORECASE)
    ):
        raise ValueError(error)
    # CTE や副問い合わせの中の SELECT は数えず、括弧の外にある 2 つ目以降の SELECT には集合演算を求める。
    depth = 0
    seen_select = False
    for index, token in enumerate(tokens):
        if token == "(":
            depth += 1
        elif token == ")":
            depth -= 1
        elif token == "SELECT" and depth == 0:
            previous = index - (2 if index and tokens[index - 1] == "ALL" else 1)
            if seen_select and tokens[previous] not in {"UNION", "INTERSECT", "EXCEPT"}:
                raise ValueError(error)
            seen_select = True
    if not seen_select:
        raise ValueError(error)


# --- テーブル名を [schema].[table] にする。スキーマを省くと dbo を使う（../../README.md「登録する」）---
def workbench_quote_name(name: str) -> str:
    parts = name.split(".")
    if len(parts) == 1:
        parts = ["dbo", *parts]
    if len(parts) != 2 or not all(parts):
        raise ValueError(f"テーブルの名前は「テーブル」か「スキーマ.テーブル」にしてください: {name}")
    return ".".join("[" + part.replace("]", "]]") + "]" for part in parts)


# --- SQL の各バッチを同じ接続で順に実行し、バッチ数を返す（../../README.md「SQL のファイルを流す」）---
def workbench_run_sql(path: str | Path, database: str | None = None) -> int:
    batches = _file_batches(path)
    with closing(odbc_connect(database)) as connection:
        _execute_batches(connection.cursor(), batches)
    print(f"[workbench] 流しました: {path}（{len(batches)} 個の塊）", file=sys.stderr)
    return len(batches)


# --- CSV の列名・列数・引用符を検査し、文字として読む。空の欄は欠損にする（../../README.md「登録する」）---
def workbench_read_csv(path: str | Path) -> tuple[list[str], list[tuple[str | None, ...]]]:
    path = Path(path)
    if not path.is_file():
        raise FileNotFoundError(f"ファイルがありません: {path}")
    with path.open(encoding="utf-8-sig", newline="") as source:
        reader = csv.reader(source, strict=True)
        columns = next(reader, [])
        if not columns or not all(columns):
            raise ValueError(f"CSV の 1 行目に、空でない列名を並べてください: {path}")
        if len({name.lower() for name in columns}) != len(columns):
            raise ValueError(f"CSV に同じ列名があります: {path}")
        rows = []
        for row in reader:
            if len(row) != len(columns):
                raise ValueError(f"CSV の行の列数が列名と一致しません: {path}")
            rows.append(tuple(value if value else None for value in row))
    return columns, rows


# --- CSV を検証してから、テーブルの準備と行の登録を同じトランザクションで行う（../../README.md「登録する」）---
def workbench_register_csv(
    csv_path: str | Path,
    table: str,
    database: str | None = None,
    create_sql: str | Path | None = None,
) -> int:
    columns, rows = workbench_read_csv(csv_path)
    target = workbench_quote_name(table)
    batches = _file_batches(create_sql) if create_sql is not None else []
    # 登録が失敗したらテーブルの準備も取り消せるよう、作成用 SQL がトランザクションを操作するのを防ぐ。
    if any(_TRANSACTION_TOKENS.intersection(_sql_tokens(_sql_code(batch))) for batch in batches):
        raise ValueError("テーブル作成用の SQL にはトランザクション操作や EXEC を含められません。")
    names = ", ".join("[" + name.replace("]", "]]") + "]" for name in columns)
    marks = ", ".join("?" for _ in columns)
    sql = f"INSERT INTO {target} ({names}) VALUES ({marks})"
    if rows or batches:
        with closing(odbc_connect(database)) as connection:
            connection.autocommit = False
            try:
                cursor = connection.cursor()
                _execute_batches(cursor, batches)
                if rows:
                    cursor.fast_executemany = True
                    cursor.executemany(sql, rows)
                connection.commit()
            except Exception:
                connection.rollback()
                raise
    print(f"[workbench] 登録しました: {target} に {len(rows)} 行", file=sys.stderr)
    return len(rows)


# --- ファイルの SHA-256 を返す（../../README.md「切り出す」）---
def workbench_sha256(path: str | Path) -> str:
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


# --- CSV の隣に置く記録のパスを返す（../../README.md「切り出す」）---
def workbench_record_path(out: str | Path) -> str:
    return re.sub(r"\.csv$", "", str(out), flags=re.IGNORECASE) + ".record.yaml"


# --- 同じ保存先への書き込みを直列化し、CSV を保存できなければ記録を戻す（../../README.md「切り出す」）---
def _publish_extract(stage: Path, out: str | Path, record_path: str) -> None:
    output = Path(out)
    record = Path(record_path)
    directory = output.parent.resolve(strict=True)
    output, record = directory / output.name, directory / record.name
    root = stage.parent.parent
    # 作業台内の保存先は相対パスで識別し、マウント先が変わっても R と Python で同じロック名を使う。
    key = record.relative_to(root) if record.is_relative_to(root) else record
    key_hash = hashlib.sha256(str(key).encode("utf-8")).hexdigest()
    lock = stage.parent / f"extract-{key_hash}.lock"
    try:
        lock.mkdir()
    except FileExistsError as error:
        raise RuntimeError(f"同じ成果物を保存中です: {record_path}") from error

    try:
        for target in (output, record):
            if target.is_symlink() or (target.exists() and not target.is_file()):
                raise ValueError(f"出力先に通常のファイルを置けません: {target}")
        # 記録を先に置く。記録の保存に失敗しても既存の CSV は残り、CSV の保存に失敗したら記録を戻せる。
        backup = stage / "previous.yaml"
        if record.exists():
            shutil.copy2(record, backup)
        try:
            os.replace(stage / "record.yaml", record)
        except OSError:
            backup.unlink(missing_ok=True)
            raise
        try:
            os.replace(stage / "extract.csv", output)
        except BaseException:
            if backup.exists():
                os.replace(backup, record)
            else:
                record.unlink()
            raise
        backup.unlink(missing_ok=True)
    finally:
        lock.rmdir()


# --- SELECT 1 文で切り出し、CSV と実行記録を保存する（../../README.md「切り出す」）---
def workbench_extract(
    sql_file: str | Path,
    out: str | Path,
    database: str | None = None,
    params: Sequence[Any] | None = None,
    run_id: str | None = None,
) -> str:
    # 実行した SQL の出所を記録できるよう、実行用の文字列と SHA-256 を同じ元バイト列から作る。
    sql_data = _read_bytes(sql_file)
    batches = workbench_split_batches(_sql_text(sql_data))
    if len(batches) != 1:
        raise ValueError(f"切り出しの SQL は、GO で分けない 1 つの SELECT にしてください: {sql_file}")
    _check_select(batches[0], sql_file)
    columns, rows = odbc_query(batches[0], database=database, params=params)
    Path(out).parent.mkdir(parents=True, exist_ok=True)
    record_path = workbench_record_path(out)
    scratch = Path(__file__).resolve().parents[2] / "_tmp"
    scratch.mkdir(exist_ok=True)
    stage = Path(tempfile.mkdtemp(prefix="extract-", dir=scratch))
    try:
        staged_csv = contract_write_csv(stage / "extract.csv", columns, rows)
        version = odbc_server_version()
        record = {
            "time": odbc_now("%Y-%m-%d %H:%M:%S"),
            "language": "Python",
            "sql_file": str(sql_file),
            "sql_sha256": hashlib.sha256(sql_data).hexdigest(),
            "database": odbc_settings()["database"] if database is None else database,
            "rows": len(rows),
            "columns": list(columns),
            "output": str(out),
            "output_sha256": workbench_sha256(staged_csv),
            "sql_server_version": version["sql_server_version"],
            "sql_server_edition": version["sql_server_edition"],
        }
        if run_id is not None:
            record["run_id"] = run_id
        (stage / "record.yaml").write_text(
            yaml.safe_dump(record, allow_unicode=True, sort_keys=False), encoding="utf-8"
        )
        _publish_extract(stage, out, record_path)
    finally:
        # 記録の復元に失敗した場合は、手動で復元できるよう退避ファイルを残す。
        if not (stage / "previous.yaml").exists():
            shutil.rmtree(stage)
    print(
        f"[workbench] 切り出しました: {out}（{len(rows)} 行。記録: {record_path}）",
        file=sys.stderr,
    )
    return str(out)
