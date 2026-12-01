# SQL Server Workbench

Mac の Docker 上で SQL Server を起動し、CSV の登録、SQL の実行、データの切り出しを行います。VS Code・DBeaver でテーブルを確認でき、R・Python で切り出すと CSV と実行記録が残ります。

以下のコマンドは、作業台のルート（`wb` があるフォルダ）で実行します。見本で動作を確かめた後、[実データを使う](#実データを使う)に進みます。 [R の実行手順](sqlserver_workbench_r/README.md#本番の手順) · [Python の実行手順](sqlserver_workbench_python/README.md#本番の手順)

## 本番の手順

### 準備

1. Mac で Docker Desktop を起動します。初回は SQL Server のイメージや ODBC ドライバーの取得にネットワーク接続が必要です。
2. SQL Server と Microsoft ODBC Driver 18 の使用条件に同意したら、作業台のルートの `.env` に次の 1 行を書きます。

   ```dotenv
   LAB_ACCEPT_EULA=Y
   ```
3. R・Python を使う場合は、使う言語の手順に従って Docker のイメージを指定します。 [R の準備](sqlserver_workbench_r/README.md#準備) · [Python の準備](sqlserver_workbench_python/README.md#準備)

`.env` の設定は `名前=値` の形で 1 行ずつ書きます。同じ名前の環境変数を設定している場合は、環境変数が優先されます。

### SQL Server を起こす・止める

```bash
./wb up
```

初回は SQL Server のイメージを用意し、指定したデータベースが無ければ作ります。データベース名の既定は `Workbench` です。`sa` のパスワードは自動生成され、データと同じ Docker ボリュームに保存されます。`./wb sql` と R・Python の作業台への接続では、保存された値が自動で使われます。

- `./wb status` でコンテナの稼働状況とデータボリュームを確認します。
- 作業が終わったら `./wb down` で SQL Server と R・Python の環境を止めます。データはボリュームに残り、次回の起動時に利用できます。
- データを消去する場合だけ `./wb destroy --yes` を使います。データボリュームを削除するため、元に戻せません。

### GUI で接続する

`./wb up` の後に `./wb sql-password` を実行し、表示されたパスワードを接続設定に入力します。

| 項目                     | 既定値・設定値                                                 |
| ------------------------ | -------------------------------------------------------------- |
| サーバー                 | `127.0.0.1`                                                  |
| ポート                   | `11435` |
| データベース             | `Workbench`                                                  |
| 認証                     | SQL Server 認証                                                |
| ユーザー                 | `sa`                                                         |
| パスワード               | `./wb sql-password` の表示値                                 |
| 暗号化                   | 必須                                                           |
| サーバー証明書を信頼する | はい。手元の作業台の自己署名証明書を使用                       |

`.env` の `LAB_SQL_PORT` や `LAB_SQL_DATABASE` を変更した場合は、接続設定にもその値を使います。

#### VS Code で SQL を実行する

1. Microsoft の **SQL Server (mssql)** 拡張を入れます。`⌘⇧P` でコマンドパレットを開き、**MS SQL: Add Connection** を選びます。
2. **Server name** に `127.0.0.1`、**Port** に `11435`、**Database name** に使用するデータベース名（既定は `Workbench`）を入力します。**Authentication type** は **SQL Login**、**User name** は `sa` です。
3. 作業台のルートで `./wb sql-password` を実行し、表示された値を **Password** に入力します。**Save Password** はオフのまま、**Encrypt** は **Mandatory** のままにします。このローカル接続では **Trust server certificate** をオンにして **Connect** を押します。
4. 左側の **SQL Server** の接続一覧で、先ほど接続したデータベースを右クリックし、**New Query** を選びます。`SELECT DB_NAME() AS database_name;` を入力し、エディター上部の **Execute Query** を押します。**Query Results** に入力したデータベース名が表示されれば接続できています。

#### DBeaver で接続する

「新しい接続」で「SQL Server」を選び、表の値を入力します。「ドライバーのプロパティ」で `encrypt` と `trustServerCertificate` を `true` にしてから、「テスト接続」で確認します。

### 登録する

R・Python で見本を登録する場合は、次の言語別手順に従います。 [R で登録](sqlserver_workbench_r/README.md#csv-を登録する) · [Python で登録](sqlserver_workbench_python/README.md#csv-を登録する)

sqlcmd で見本の CSV を登録する場合は、次を実行します。`dbo.example_visits` を作り直すため、そのテーブルの既存データは消えます。見本では `loaded_rows` が `5` になります。

```bash
./wb sql sql/register/example-visits-bulk.sql
```

sqlcmd の `BULK INSERT` から見た `data/` は `/workbench/data/` です。見本は UTF-8 の CSV を UTF-8 の照合順序の `varchar` 列に読み込みます。`nvarchar` 列や UTF-8 以外の照合順序を使う場合は、R または Python の登録手順を使います。照合順序の既定は `Japanese_XJIS_140_CI_AS_UTF8` です。`LAB_SQL_COLLATION` の設定は新規データベースを作るときに効きます。

### 切り出す

切り出しの SQL は `sql/extract/` に置き、結果を返す `SELECT` 1 文で書きます。CTE を使えます。R または Python で SQL ファイルと出力先の CSV を指定します。 [R で切り出す](sqlserver_workbench_r/README.md#切り出す) · [Python で切り出す](sqlserver_workbench_python/README.md#切り出す)

### RStudio Server・JupyterLab で使う

RStudio Server と JupyterLab は同じ Mac の `127.0.0.1` から開きます。既定ではログイン操作は不要です。起動方法とコンソールでの実行例は言語別の手順を参照してください。 [RStudio Server](sqlserver_workbench_r/README.md#rstudio-server-で実行する) · [JupyterLab](sqlserver_workbench_python/README.md#jupyterlab-で実行する)

### Quarto で見本を実行する

Quarto 文書を描画すると、見本 CSV を登録し、既存の SQL で切り出した結果を HTML で確認できます。作業台のルートで、まず見本用データベースを作ります。

```bash
LAB_SQL_DATABASE=WorkbenchQuarto ./wb up
```

使う言語の Quarto 対応イメージを設定し、R なら `./wb r-quarto`、Python なら `./wb python-quarto` を実行します。両方試す場合は、同じ見本テーブルを使うので順に実行してください。描画のたびに `WorkbenchQuarto` の `dbo.example_visits` を作り直します。 [R の実行手順](sqlserver_workbench_r/README.md#quarto-で見本を実行する) · [Python の実行手順](sqlserver_workbench_python/README.md#quarto-で見本を実行する)

見本では 5 行を登録し、3 行を切り出します。使用した言語のフォルダで `outputs/reports/<run_id>/example-visits.html` を開いて表を確認します。同じ実行 ID で `outputs/extracts/<run_id>/` の CSV と YAML、`outputs/repro/<run_id>/` の実行記録を開けます。

## 実データを使う

### 1. データベースを決める

見本と同じ `Workbench` に、実データ用の別テーブルを作れます。データベースも分ける場合は、作業台のルートの `.env` に次の行を書き、ルートで `./wb up` を実行します。GUI を使う場合も、このデータベース名で接続します。

```dotenv
LAB_SQL_DATABASE=WorkbenchReal
```

RStudio Server や JupyterLab を起動済みの場合は、`./wb r` または `./wb python` をもう一度実行し、設定を反映します。

### 2. CSV と SQL を用意する

次の例は、`visit_id` と `visit_date` の 2 列を登録する場合です。実データに合わせて列名、型、テーブル名を揃えてください。

作業台のルートで `data/project/` を作り、実データを **`data/project/visits-real.csv`** に保存します。`project` は任意のフォルダ名です。別の名前にした場合は、登録時のパスにも同じ名前を使います。`data/project/` の CSV は Git の追跡対象外です。

```bash
mkdir -p data/project
```

CSV は UTF-8 のカンマ区切りで、先頭行にテーブルの列名を書きます。各行の列数を先頭行と揃えます。R・Python で登録すると、空欄は SQL Server の `NULL` になります。

```csv
visit_id,visit_date
1,2026-04-01
2,2026-04-02
```

**`sql/register/visits-real-create.sql`** に、初回に作るテーブルの定義を書きます。この例では `visit_id` は重複できず、日付には `YYYY-MM-DD` 形式を使います。

```sql
CREATE TABLE dbo.visits_real (
    visit_id int NOT NULL PRIMARY KEY,
    visit_date date NOT NULL
);
```

**`sql/extract/visits-real.sql`** に、切り出しに使う `SELECT` を 1 文書きます。`FROM` に登録先のテーブル名を指定し、条件で絞る場合は `WHERE` を加えます。

```sql
SELECT visit_id, visit_date
FROM dbo.visits_real
ORDER BY visit_id;
```

### 3. 登録して切り出す

登録方法を1つ選びます。R・Python のコマンドは作業台のルートで実行し、CSV を `../data/project/visits-real.csv` と指定します。コンテナ内では各言語のフォルダが作業場所になるため、共通の入力は `../data/` と `../sql/` で指定します。 [R で登録と切り出し](sqlserver_workbench_r/README.md#実データを使う) · [Python で登録と切り出し](sqlserver_workbench_python/README.md#実データを使う)

#### SQL で実データの CSV を登録する

SQL の `BULK INSERT` を使う場合は、CSV を UTF-8、改行を LF で保存し、列の順序をテーブルと揃えます。作業台の `data/project/visits-real.csv` は、SQL Server のコンテナから `/workbench/data/project/visits-real.csv` として読み込めます。フォルダ名やファイル名を変えた場合は、`FROM` のパスを変更します。

次のクエリを **`sql/register/visits-real-bulk.sql`** に保存します。

```sql
BULK INSERT dbo.visits_real
FROM '/workbench/data/project/visits-real.csv'
WITH (
    FORMAT = 'CSV',
    FIRSTROW = 2,
    CODEPAGE = 'RAW',
    FIELDTERMINATOR = ',',
    ROWTERMINATOR = '0x0a',
    TABLOCK
);

SELECT COUNT(*) AS loaded_rows FROM dbo.visits_real;
```

**ターミナルで実行する場合**は、作業台のルートで次を実行します。既存のテーブルに追加する場合は、2行目のテーブル作成を省きます。

```bash
./wb up
./wb sql sql/register/visits-real-create.sql
./wb sql sql/register/visits-real-bulk.sql
```

**VS Code または DBeaver で実行する場合**は、[GUI で接続する](#gui-で接続する)の手順で登録先のデータベースに接続します。初回は `visits-real-create.sql` を実行し、続けて `visits-real-bulk.sql` を実行します。

`loaded_rows` で登録後のテーブル全体の行数を確認します。上の CSV 例を空のテーブルに登録すると `2` になります。登録後の切り出しには、上の R または Python の手順を使えます。

**SQL にも実行 ID を付ける場合**は、言語別の「SQL のファイルを流す」の手順を使います。初回はテーブル作成 SQL を実行してから、登録 SQL と CSV の両方を指定します。`BULK INSERT` の `FROM` は SQL Server から見たパスで、コマンドに渡す CSV の引数は R・Python のコンテナから見たパスです。 [R で記録](sqlserver_workbench_r/README.md#sql-のファイルを流す) · [Python で記録](sqlserver_workbench_python/README.md#sql-のファイルを流す)

## 結果の確認

言語別の手順で見本の CSV を登録すると `dbo.example_visits` に 5 行入ります。見本の SQL は `2026-04-02` 以降の 3 行を切り出します。

1. R・Python で登録したら、端末の「登録しました」に出るテーブル名と行数を確認します。R・Python の記録付きコマンドには、入力ファイルのパスと SHA-256、接続先のデータベース、登録件数が残ります。
2. 切り出し後は、端末に表示された `run_id` で CSV と実行記録を開きます。R・Python の登録と切り出しを別コマンドで行うと別々の ID が発行されます。同じ ID で追う場合は言語別 README のまとめて実行する手順を使います。

各パスは、使った言語のフォルダ（`sqlserver_workbench_r/` または `sqlserver_workbench_python/`）から見た場所です。

| 生成されるもの | 保存先 | 確認すること |
|---|---|---|
| 切り出した CSV | `outputs/extracts/<run_id>/<出力名>.csv` | 列名、データ行、抽出条件 |
| 切り出しの記録 | CSV と同じ場所の `<出力名>.record.yaml` | 実行 ID、データベース、実行した抽出 SQL と SHA-256、行数 |
| 実行記録 | `outputs/repro/<run_id>/<run_id>_run.json` | 成否（`status`）、入力（`inputs`）、登録先と件数（`ledger`）、成果物（`artifacts`） |

`wb r-run` と `wb python-run` で起動した場合は、イメージ内で Git 情報を取得できなくても、Mac 側で取得できたコミットと未コミット変更の有無が実行記録に残ります。

上の CSV の場所は、出力先を `outputs/extracts/<出力名>.csv` と指定した場合の例です。コマンドは出力先に実行 ID のフォルダを作るので、同じ出力名でも実行ごとに結果が残ります。CSV は BOM 付きの UTF-8 で、欠損値は空欄になります。

`./wb sql` と GUI から直接実行した SQL で使用した入力や操作を後から確認する場合は、入力 CSV と実行した SQL を保管します。

## 用途別の操作

### SQL のファイルを流す

`sql/` の下に SQL ファイルを置き、ファイル名を指定して実行します。次の例は、見本テーブルを空の状態に作り直します。

```bash
./wb sql sql/register/example-visits-create.sql
```

`:r` などの sqlcmd コマンドを含むファイルも実行できます。`./wb sql` を引数なしで実行すると対話モードになります。終わるときは `exit` を入力します。

### 接続確認用のデータを入れる

`./wb sample` は接続確認用のデータを `OdbcLab` に登録します。ここまでの手順で使う `Workbench` の CSV 登録とは別の操作です。

### ODBC ドライバー一式

R・Python のコマンドを初めて実行すると、必要に応じて使うイメージに対応する ODBC ドライバーを取得して用意します。先に用意する場合は、イメージに合わせて `./wb driver linux/arm64` または `./wb driver linux/amd64` を実行します。

### 既存の SQL Server に接続する

R・Python の接続先を変えるには、`.env` に `LAB_SQL_SERVER`（例 `tcp:ホスト名,1433`）、`LAB_SQL_DATABASE`、`LAB_SQL_USER`、`LAB_SQL_PASSWORD` を設定します。証明書は既定で検証します。接続先に応じて `LAB_TRUST_SERVER_CERTIFICATE` や `LAB_ODBC_EXTRA`（接続文字列に追加する設定）を指定できます。

### 作業台のパスワードを引き継ぐ・変更する

- 自動生成を導入する前のデータボリュームを使う場合は、既存の `sa` パスワードを `LAB_SQL_PASSWORD` に指定して一度 `./wb up` を実行します。保存後は設定から外せます。
- パスワードを変更する場合は、SQL Server で `ALTER LOGIN [sa] WITH PASSWORD = N'新しいパスワード';` を実行します。新しい値を `LAB_SQL_PASSWORD` に指定し、`./wb down`、`./wb up` の順に実行すると保存値も更新されます。

## ライセンスと引用

- コードは [MIT](https://opensource.org/license/mit)（`LICENSE`）です。
- この環境を引用するときは、`CITATION.cff` の情報を使ってください。作者への問い合わせ先も、`CITATION.cff` にあります。

## AI の使用

コードと文書は、AI のコーディング支援を道具として使って書いた。Anthropic の [Claude Opus 5.5](https://www.anthropic.com/claude/opus)（[Claude Code](https://code.claude.com/docs/en/overview) で使った）とOpenAI の [GPT-6.2 Sol](https://developers.openai.com/api/docs/models/gpt-6.2-sol)（[Codex](https://openai.com/codex/) で使った）で開発した。
