# --- SELECT 1 文で切り出し、CSV と記録を保存する（../../README.md「切り出す」）---
source("tools/workbench-run.R", encoding = "UTF-8")
workbench_run_command("extract", commandArgs(trailingOnly = TRUE))
