# --- 作業台の関数をまとめて読み込む（../../README.md「RStudio Server・JupyterLab で使う」）---
local({
  # source() に渡されたパスを基準にする。testthat が作業ディレクトリを変えても同じ R/ を読む。
  source_paths <- lapply(sys.frames(), function(frame) frame$ofile)
  loader <- tail(Filter(is.character, source_paths), 1L)
  directory <- if (length(loader)) dirname(loader[[1L]]) else "R"
  for (file in c("odbc.R", "odbc-output.R", "workbench.R")) {
    source(file.path(directory, file), local = parent.env(environment()), encoding = "UTF-8")
  }
})
