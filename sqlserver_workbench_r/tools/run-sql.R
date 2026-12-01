# --- SQL ファイルを実行する（../../README.md「SQL のファイルを流す」）---
source("tools/workbench-run.R", encoding = "UTF-8")
workbench_run_command("sql", commandArgs(trailingOnly = TRUE))
