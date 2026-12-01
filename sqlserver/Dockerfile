# 作業台の SQL Server 2022 CU28（x86-64 だけ。sqlserver-odbc-lab の sqlserver/Dockerfile と同じ土台）。
ARG SQLSERVER_SHA256=4525e3efac9f3e241cb003bb2ff2a82818b502f37e12049d788b1a9fa7e13b7f
FROM mcr.microsoft.com/mssql/server:2022-CU28-ubuntu-22.04@sha256:${SQLSERVER_SHA256}

# 無償の開発・テスト用エディションを既定にする。
ENV MSSQL_PID=Developer

# 見本のデータを登録する入口（コンテナの中の sqlcmd で sql/setup-fixture.sql を流す。./wb sample が使う）
COPY --chmod=0755 load-fixture.sh /usr/local/bin/lab-load-fixture
