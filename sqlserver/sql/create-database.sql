-- ./wb up が sqlcmd にデータベース名 DB と照合順序 COLLATION を渡す。
-- 照合順序は新規作成時に適用する。既定の照合順序では varchar に UTF-8 の日本語を格納できる。
IF DB_ID(N'$(DB)') IS NULL
    CREATE DATABASE [$(DB)] COLLATE $(COLLATION);
GO
