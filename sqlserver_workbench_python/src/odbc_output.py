# --- 検査の判定・時刻・CSV の書き出しと結果の一覧（README.md「確認」）---
from __future__ import annotations

import math
import numbers
import os
import sys
from collections.abc import Iterable, Sequence
from datetime import date, datetime
from decimal import Decimal
from pathlib import Path
from typing import Any
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

#: 検査の結果の表の列（検査・PASS/FAIL・補足）。
CHECK_COLUMNS = ["check", "status", "detail"]


# --- 検査の結果の行（検査・PASS/FAIL・補足）（README.md「接続」）---
def odbc_check_row(check: str, status: str, detail: str = "") -> tuple[str, str, str]:
    return (check, status, detail)


# --- 今の時刻を書式どおりに（TZ の時刻帯。無ければ Asia/Tokyo。系の時刻帯の設定に頼らない）（../contract/runtime.yaml）---
def odbc_now(fmt: str) -> str:
    try:
        now = datetime.now(ZoneInfo(os.environ.get("TZ") or "Asia/Tokyo"))
    except (ZoneInfoNotFoundError, ValueError):
        now = datetime.now()
    return now.strftime(fmt)


# --- 検証の結果を 1 行、outputs/tables/lab-results.csv に足す（時刻・種類・PASS/WARN/FAIL・通らなかった項目・run_id・詳しい結果のファイル）（README.md「確認」）---
def odbc_append_result(
    kind: str, statuses: Sequence[str], items: Sequence[str], file: str | Path, run_id: str = ""
) -> Path:
    if len(items) != len(statuses):
        raise ValueError("items と statuses の長さが違います。")
    path = Path(os.environ.get("LAB_RESULTS_FILE", Path("outputs") / "tables" / "lab-results.csv"))
    path.parent.mkdir(parents=True, exist_ok=True)
    result = "FAIL" if "FAIL" in statuses else "WARN" if "WARN" in statuses else "PASS"
    if result != "FAIL" and None in statuses:
        raise ValueError("判定に欠損があります。")
    failed = "・".join(i for i, s in zip(items, statuses, strict=True) if s not in ("PASS", "SKIP"))
    values = [odbc_now("%Y-%m-%d %H:%M:%S"), kind, result, failed, run_id, str(file)]
    new = not path.is_file()
    with path.open("a", encoding="utf-8-sig" if new else "utf-8", newline="") as sink:
        if new:
            header = ["time", "kind", "result", "failed", "run_id", "file"]
            sink.write(",".join(contract_csv_quote(name) for name in header) + "\n")
        sink.write(",".join(contract_csv_quote(value) for value in values) + "\n")
    return path


# --- 検査の結果を outputs/tables/checks/<時刻>_<検査>.csv に書く（items は結果の一覧に出す項目の名前）（README.md「接続」）---
def odbc_write_check(
    name: str,
    rows: Sequence[Sequence[Any]],
    columns: Iterable[str] = CHECK_COLUMNS,
    items: Sequence[str] | None = None,
) -> Path:
    directory = Path(os.environ.get("LAB_CHECKS_DIR", Path("outputs") / "tables" / "checks"))
    directory.mkdir(parents=True, exist_ok=True)
    path = directory / f"{odbc_now('%Y%m%d_%H%M%S')}_{name}.csv"
    columns = list(columns)
    contract_write_csv(path, columns, rows)
    if "status" not in columns:
        raise ValueError("status 列がありません。")
    status = columns.index("status")
    if items is None:
        check = columns.index("check")
        items = [row[check] for row in rows]
    odbc_append_result(name, [row[status] for row in rows], items, path)
    print(f"[odbc] 結果: {path}", file=sys.stderr, flush=True)
    return path


# --- 表を outputs/tables/<run_id>/<file> に約束事の CSV で書き、そのパスを返す（README.md「確認」）---
def odbc_write_table(
    root: Path, run_id: str, file: str, columns: Sequence[str], rows: Iterable[Sequence[Any]]
) -> Path:
    directory = Path(root) / "outputs" / "tables" / run_id
    directory.mkdir(parents=True, exist_ok=True)
    return contract_write_csv(directory / file, columns, rows)


# --- 段ごとの判定と補足を outputs/tables/<run_id>/<name>-checks.csv に書き、そのパスを返す（README.md「確認」）---
def odbc_write_stages(
    root: Path, run_id: str, name: str, checks: dict[str, str], details: dict[str, str]
) -> Path:
    rows = [
        odbc_check_row(check, status, details.get(check, "")) for check, status in checks.items()
    ]
    return odbc_write_table(root, run_id, f"{name}-checks.csv", CHECK_COLUMNS, rows)


# --- 文字を二重引用符で囲む（中の " は "" にする）（../README.md「CSV の書き方」）---
def contract_csv_quote(text: str) -> str:
    return '"' + str(text).replace('"', '""') + '"'


# --- 日時を、その値の時刻帯の壁時計で書く（秒の端数はマイクロ秒まで、末尾の 0 は落とす）（../README.md「CSV の書き方」）---
def contract_csv_datetime(value: datetime) -> str:
    text = (
        f"{value.year:04d}-{value.month:02d}-{value.day:02d} "
        f"{value.hour:02d}:{value.minute:02d}:{value.second:02d}"
    )
    return text + (f".{value.microsecond:06d}".rstrip("0") if value.microsecond else "")


# --- 1 つの値を、決まりどおりの欄の文字にする（None は空の欄。書けない型と有限でない数は止める）（../README.md「CSV の書き方」）---
def contract_csv_field(value: Any, name: str | None = None) -> str:
    if value is None:
        return ""
    if isinstance(value, str):
        return contract_csv_quote(value)
    if isinstance(value, bool):
        return "TRUE" if value else "FALSE"
    if isinstance(value, numbers.Integral):
        return str(int(value))
    if isinstance(value, (numbers.Real, Decimal)):
        if name is not None and isinstance(value, Decimal) and not value.is_finite():
            raise ValueError(f"{name} 列に有限でない数があります。")
        number = float(value)
        if not math.isfinite(number):
            if name is not None:
                raise ValueError(f"{name} 列に有限でない数があります。")
            raise ValueError(f"有限でない数は書けません: {value!r}")
        return f"{number:.15g}"
    if isinstance(value, datetime):
        return contract_csv_datetime(value)
    if isinstance(value, date):
        return f"{value.year:04d}-{value.month:02d}-{value.day:02d}"
    if name is not None:
        raise TypeError(f"{name} 列は CSV に書けない型です（{type(value).__name__}）。")
    raise TypeError(f"CSV に書けない型です: {type(value).__name__}")


# --- 表を、R と Python で同じバイトになる CSV に書く（../README.md「CSV の書き方」）---
# 検査・実行のコンテナは src/ を読まないため、tools/lab_common.py に文字の表用の書き出しを持つ。文字の表と同じ時刻・時刻帯の結果一覧は同じバイトになる。
def contract_write_csv(
    path: str | Path, columns: Sequence[str], rows: Iterable[Sequence[Any]]
) -> Path:
    path = Path(path)
    lines = [",".join(contract_csv_quote(name) for name in columns)]
    for row in rows:
        if len(row) != len(columns):
            raise ValueError("行の列数が見出しと一致しません。")
        fields = (contract_csv_field(value, name) for name, value in zip(columns, row, strict=True))
        lines.append(",".join(fields))
    with path.open("w", encoding="utf-8-sig", newline="") as sink:
        sink.write("\n".join(lines) + "\n")
    return path
