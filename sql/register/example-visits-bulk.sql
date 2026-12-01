-- ./wb sql sql/register/example-visits-bulk.sql で実行する。
-- sqlcmd の :r で見本テーブルを作り直し、コンテナ内の /workbench/data から CSV を読み込む。
-- RAW は CSV のバイトをそのまま取り込む。日本語を格納する varchar 列には UTF-8 の照合順序が必要。
:r /workbench/sql/register/example-visits-create.sql
BULK INSERT dbo.example_visits
FROM '/workbench/data/example/example-visits.csv'
WITH (
    FORMAT = 'CSV',
    FIRSTROW = 2,
    CODEPAGE = 'RAW',
    FIELDTERMINATOR = ',',
    ROWTERMINATOR = '0x0a',
    TABLOCK
);
GO
SELECT COUNT(*) AS loaded_rows FROM dbo.example_visits;
GO
