# --- SELECT 1 文で切り出し、CSV と記録を保存する（../../README.md「切り出す」）---
import sys

from workbench_run import run_command

run_command("extract", sys.argv[1:])
