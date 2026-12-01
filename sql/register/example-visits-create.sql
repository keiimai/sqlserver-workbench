-- 見本テーブルを作り直す。既存の行は削除される。
-- ward の varchar 列はデータベースの照合順序を使う。
DROP TABLE IF EXISTS dbo.example_visits;
GO
CREATE TABLE dbo.example_visits (
    visit_id int NOT NULL PRIMARY KEY,
    visit_date date NOT NULL,
    ward varchar(40) NOT NULL,
    age int NOT NULL,
    score decimal(4, 1) NULL
);
GO
