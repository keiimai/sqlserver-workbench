#!/bin/sh
# --- JupyterLab を起動する。トークンが空なら認証を無効にする（../../README.md「RStudio Server・JupyterLab で使う」）---
set -eu
set --
if [ -z "${JUPYTER_TOKEN:-}" ]; then
    set -- --IdentityProvider.token= --PasswordIdentityProvider.hashed_password=
fi
exec jupyter lab --ip=0.0.0.0 --port=8888 --no-browser --allow-root \
    --ServerApp.root_dir=/home/lab/sqlserver_workbench/sqlserver_workbench_python "$@"
