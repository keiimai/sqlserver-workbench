# --- 登録・切り出し・SQL 実行を実行 ID に紐づける（../../README.md「結果の確認」）---
import os
import sys
import warnings
from pathlib import Path

import repro
from odbc import odbc_settings
from workbench import (
    workbench_extract,
    workbench_quote_name,
    workbench_record_path,
    workbench_register_csv,
    workbench_run_sql,
)


def run_command(operation: str, args: list[str], *, document: str | None = None) -> repro.RunState:
    create = csv_path = table = select = out = sql = None
    additional_inputs = []
    if operation == "register":
        if len(args) not in (2, 3):
            sys.exit("使い方: python3 tools/register.py <CSV> <テーブル> [テーブル作成 SQL]")
        csv_path, table = args[:2]
        create = args[2] if len(args) == 3 else None
    elif operation == "extract":
        if len(args) != 2:
            sys.exit("使い方: python3 tools/extract.py <抽出 SQL> <出力 CSV>")
        select, out = args
    elif operation == "sql":
        if not args:
            sys.exit("使い方: python3 tools/run_sql.py <SQL> [関連する入力ファイル ...]")
        sql, *additional_inputs = args
    elif operation == "register-extract":
        if len(args) not in (4, 5):
            sys.exit(
                "使い方: python3 tools/workbench_run.py register-extract "
                "<CSV> <テーブル> <抽出 SQL> <出力 CSV> [テーブル作成 SQL]"
            )
        csv_path, table, select, out = args[:4]
        create = args[4] if len(args) == 5 else None
    else:
        sys.exit("操作を指定してください: register-extract")

    # --- 入力は、登録と切り出しに使うファイルを実行前に記録する ---
    inputs = [csv_path, create, select, sql, *additional_inputs, document]
    inputs = [path for path in inputs if path is not None]
    cfg = repro.config_defaults()
    cfg["experiment_name"] = operation
    cfg["data"]["mode"] = "unspecified"
    state = repro.run(cfg, inputs=inputs)

    # --- イメージの中で Git 情報を取得できなければ、wb が渡した値を記録する ---
    host_commit = os.getenv("WB_GIT_COMMIT")
    if state.git_commit is None and host_commit:
        state.git_commit = host_commit
        state.git_dirty = {"true": True, "false": False}.get(os.getenv("WB_GIT_DIRTY", ""))
        repro.log(f"code git (host) = {host_commit} dirty={state.git_dirty}")
        if state.git_dirty:
            warnings.warn("ホストの作業ツリーに未コミットの変更があります（git_dirty = true）。",
                          RuntimeWarning, stacklevel=2)

    try:
        missing = [path for path in inputs if not Path(path).is_file()]
        if missing:
            raise FileNotFoundError(f"入力ファイルがありません: {', '.join(missing)}")
        state.ledger["database"] = odbc_settings()["database"]
        if table is not None:
            state.ledger["table"] = workbench_quote_name(table)
            state.ledger["registered_rows"] = workbench_register_csv(csv_path, table, create_sql=create)
        if sql is not None:
            state.ledger["sql_batches"] = workbench_run_sql(sql)
        if select is not None:
            # --- 同じ出力名を指定しても、実行ごとに CSV と記録が残る ---
            path = Path(out)
            output = path.parent / state.run_id / path.name
            workbench_extract(select, output, run_id=state.run_id)
            state.artifacts = [output, workbench_record_path(output)]
    except BaseException as error:
        # 登録後に切り出しが失敗した場合も、登録件数を記録に残す。
        repro.fail(state, error)
        raise
    return repro.finish(state)


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "render":
        repro.render(sys.argv[2])
    else:
        run_command(sys.argv[1] if len(sys.argv) > 1 else "", sys.argv[2:])
