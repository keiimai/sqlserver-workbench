# R の実行手順

R から SQL Server に CSV を登録し、SQL ファイルを実行して、結果を CSV に切り出します。ターミナルのコマンドは作業台のルート（`wb` があるフォルダ）で実行します。 [共通の準備](../README.md#準備) · [結果の確認](../README.md#結果の確認)

## 本番の手順

まず見本を登録して切り出します。結果を確認したら、[実データを使う](#実データを使う)に進みます。

### 準備

R の Docker イメージを `.tar` で受け取った場合は、保存先を指定して読み込みます。以下は「ダウンロード」に保存した場合の例です。ファイル名は実際の名前に置き換えます。

```bash
./wb image "$HOME/Downloads/r-image.tar"
```

表示されたイメージ名を、作業台のルートの `.env` に `LAB_R_IMAGE=イメージ名` の形で書きます。すでに Docker にあるイメージを使う場合は、`docker image ls` で名前とタグを確認し、`名前:タグ` の形で設定します。`DBI`・`odbc`・`yaml`・`digest`・`jsonlite` と `libodbc.so.2` を使えるイメージが必要です。

```bash
./wb up
```

### CSV を登録する

見本の CSV を `dbo.example_visits` に登録します。最後の引数の SQL は見本テーブルを作り直すため、成功するとそのテーブルの既存データは見本に置き換わります。

```bash
./wb r-run tools/register.R ../data/example/example-visits.csv dbo.example_visits ../sql/register/example-visits-create.sql
```

見本では `5 行` と表示されます。既存のテーブルに対して行を追加する場合は、最後の引数を省きます。実データ用のコマンドは [実データを使う](#実データを使う)を参照してください。CSV の空欄は SQL Server の `NULL` として登録されます。

### 切り出す

```bash
./wb r-run tools/extract.R ../sql/extract/example-visits-by-ward.sql outputs/extracts/visits-by-ward.csv
```

端末に表示された `run_id` のフォルダ `sqlserver_workbench_r/outputs/extracts/<run_id>/` に `visits-by-ward.csv` と `visits-by-ward.record.yaml` があることを確認します。見本では CSV にデータが 3 行あり、記録の `rows` は 3 です。

### RStudio Server で実行する

```bash
./wb r
```

同じ Mac のブラウザで [RStudio Server](http://127.0.0.1:18788/) を開きます。既定ではログイン不要です。ログインを使う場合は `LAB_RSTUDIO_PASSWORD` を設定し、ユーザー名 `rstudio` で入ります。`LAB_RSTUDIO_PORT` を変えた場合は表示されたポートを使います。

コマンドで見本を登録済みの場合は、R コンソールから次のコードで同じ切り出しを実行できます。

```r
setwd("/home/rstudio/sqlserver_workbench/sqlserver_workbench_r")
source("tools/workbench-run.R", encoding = "UTF-8")
workbench_run_command("extract", c("../sql/extract/example-visits-by-ward.sql",
                                   "outputs/extracts/visits-by-ward.csv"))
```

### Quarto で見本を実行する

`LAB_R_IMAGE` に、[準備](#準備)の要件に加えて Quarto と `knitr` を使えるイメージを指定します。作業台のルートで次を実行します。

```bash
LAB_SQL_DATABASE=WorkbenchQuarto ./wb up
./wb r-quarto
```

[見本の Quarto 文書](notebooks/example-visits.qmd)が、見本 CSV を `WorkbenchQuarto` の `dbo.example_visits` に登録し、既存の抽出 SQL で切り出します。描画するたびに、この見本テーブルの中身が見本 CSV に置き換わります。

端末に表示された実行 ID を使い、`sqlserver_workbench_r/outputs/reports/<run_id>/example-visits.html` をブラウザで開きます。登録は 5 行、切り出しは 3 行です。同じ実行 ID で、`outputs/extracts/<run_id>/` の CSV と YAML、`outputs/repro/<run_id>/` の実行記録も確認できます。

## 実データを使う

作業台のルートに `data/project/` を作り、実データの CSV を `data/project/visits-real.csv` に保存します。[ルート README の準備手順](../README.md#実データを使う)に沿って、テーブル作成 SQL と切り出し SQL も用意します。以下のコマンドは作業台のルートから実行します。

### 1. 実データを登録する

コンテナ内の作業場所から CSV を参照するため、登録コマンドには `../data/project/visits-real.csv` を渡します。フォルダ名やファイル名を変えた場合は、この引数を変更します。

```bash
./wb r-run tools/register.R ../data/project/visits-real.csv dbo.visits_real ../sql/register/visits-real-create.sql
```

初回の登録では、最後の引数でテーブルを作ります。既存の `dbo.visits_real` に行を追加する場合は、最後の SQL ファイルの引数を省きます。「登録しました」に表示された行数が、今回追加したい件数と合うことを確認します。

SQL で登録する場合は、[BULK INSERT の手順](../README.md#sql-で実データの-csv-を登録する)を使います。

### 2. 実データを切り出す

```bash
./wb r-run tools/extract.R ../sql/extract/visits-real.sql outputs/extracts/visits-real.csv
```

端末に表示された `run_id` を使い、`sqlserver_workbench_r/outputs/extracts/<run_id>/` の `visits-real.csv` と `visits-real.record.yaml` を開きます。YAML の `database` と `sql_file` が指定したものか、`rows` が CSV のデータ行数と合うかを確認します。このフォルダと同じ ID の JSON が `outputs/repro/<run_id>/` にあります。

### 3. 切り出した CSV を読む

上で起動した RStudio Server のコンソールを使う場合は、`sqlserver_workbench_r/` を作業フォルダとして切り出し時の ID を入力して次を実行します。

```r
run_id <- "端末に表示された実行 ID"
visits <- read.csv(file.path("outputs/extracts", run_id, "visits-real.csv"),
                   fileEncoding = "UTF-8-BOM")
head(visits)
```

### 登録と切り出しを同じ実行 ID で記録する

CSV の登録と切り出しをまとめて行うときは、上の個別コマンドに代えて次を実行します。既存テーブルに行を追加する場合は、最後のテーブル作成 SQL を省きます。

```bash
./wb r-run tools/workbench-run.R register-extract \
  ../data/project/visits-real.csv dbo.visits_real \
  ../sql/extract/visits-real.sql outputs/extracts/visits-real.csv \
  ../sql/register/visits-real-create.sql
```

実行記録の `ledger` で登録先と登録件数を、`artifacts` で切り出した CSV と YAML を確認できます。

## 停止する

```bash
./wb down
```

SQL Server と R・Python のコンテナを停止します。登録済みのデータと切り出した CSV・記録は、次回も利用できます。

## 用途別の操作

### SQL のファイルを流す

SQL ファイルを実行して記録を残す場合に使います。次の例は、見本テーブルを空の状態に作り直します。R と Python の実行では、引用符やコメントの外にある `GO` だけの行で SQL を分けます。`:r` などを含む場合は、ルート README の sqlcmd 手順を使います。 [sqlcmd の手順](../README.md#sql-のファイルを流す)

```bash
./wb r-run tools/run-sql.R ../sql/register/example-visits-create.sql
```

`BULK INSERT` などで SQL が CSV を読む場合は、SQL ファイルの後ろに CSV も指定すると、両方のパスと SHA-256 が実行記録に残ります。

```bash
./wb r-run tools/run-sql.R ../sql/register/visits-real-bulk.sql ../data/project/visits-real.csv
```

実行記録の `ledger` に実行した SQL のバッチ数が残ります。登録後の行数は、GUI で `SELECT COUNT(*) FROM dbo.visits_real;` を実行して確認できます。
