#!/bin/sh
# 自作データを登録する（/lab/sql/setup-fixture.sql を UTF-8 として sqlcmd で流す。対象テーブルは作り直す）。
set -eu
SQLCMDPASSWORD="$MSSQL_SA_PASSWORD" /opt/mssql-tools18/bin/sqlcmd \
    -S localhost -U sa -C -b -f 65001 -i /lab/sql/setup-fixture.sql
printf '%s\n' 'SQL SERVER FIXTURE LOADED'
