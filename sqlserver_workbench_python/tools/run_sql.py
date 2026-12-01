# --- SQL ファイルを実行する（../../README.md「SQL のファイルを流す」）---
import sys

from workbench_run import run_command

run_command("sql", sys.argv[1:])
