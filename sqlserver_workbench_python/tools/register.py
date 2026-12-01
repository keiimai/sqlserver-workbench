# --- CSV をテーブルに登録する（../../README.md「登録する」）---
import sys

from workbench_run import run_command

run_command("register", sys.argv[1:])
