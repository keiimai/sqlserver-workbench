#!/bin/sh
# --- RStudio Server を起動する。パスワードが空なら認証を無効にする（../../README.md「RStudio Server・JupyterLab で使う」）---
set -eu
if [ -z "${PASSWORD:-}" ]; then
    export DISABLE_AUTH=true
fi
exec "$@"
