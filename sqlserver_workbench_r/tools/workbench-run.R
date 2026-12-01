# --- 登録・切り出し・SQL 実行を実行 ID に紐づける（../../README.md「結果の確認」）---
source("R/load.R", encoding = "UTF-8")
source("R/repro.R", encoding = "UTF-8")

workbench_run_command <- function(operation, args, document = NULL) {
  parameters <- switch(operation,
    register = {
      if (!length(args) %in% 2:3) {
        stop("使い方: Rscript tools/register.R <CSV> <テーブル> [テーブル作成 SQL]", call. = FALSE)
      }
      list(csv = args[[1L]], table = args[[2L]], create = if (length(args) == 3L) args[[3L]])
    },
    extract = {
      if (length(args) != 2L) {
        stop("使い方: Rscript tools/extract.R <抽出 SQL> <出力 CSV>", call. = FALSE)
      }
      list(select = args[[1L]], out = args[[2L]])
    },
    sql = {
      if (!length(args)) {
        stop("使い方: Rscript tools/run-sql.R <SQL> [関連する入力ファイル ...]", call. = FALSE)
      }
      list(sql = args[[1L]], additional_inputs = args[-1L])
    },
    "register-extract" = {
      if (!length(args) %in% 4:5) {
        stop(paste("使い方: Rscript tools/workbench-run.R register-extract",
                   "<CSV> <テーブル> <抽出 SQL> <出力 CSV> [テーブル作成 SQL]"), call. = FALSE)
      }
      list(csv = args[[1L]], table = args[[2L]], select = args[[3L]],
           out = args[[4L]], create = if (length(args) == 5L) args[[5L]])
    },
    stop("操作を指定してください: register-extract", call. = FALSE)
  )

  # --- 入力は、登録と切り出しに使うファイルを実行前に記録する ---
  inputs <- c(parameters$csv, parameters$create, parameters$select, parameters$sql,
              parameters$additional_inputs, document)
  cfg <- repro_config_defaults()
  cfg$experiment_name <- operation
  cfg$data$mode <- "unspecified"
  state <- repro_run(cfg, inputs = inputs)

  # --- イメージの中で Git 情報を取得できなければ、wb が渡した値を記録する ---
  host_commit <- Sys.getenv("WB_GIT_COMMIT")
  if (is.na(state$git_commit) && nzchar(host_commit)) {
    state$git_commit <- host_commit
    state$git_dirty <- as.logical(Sys.getenv("WB_GIT_DIRTY"))
    if (isTRUE(state$git_dirty)) {
      warning("ホストの作業ツリーに未コミットの変更があります（git_dirty = TRUE）。", call. = FALSE)
    }
  }

  failed <- function(error) {
    # 登録後に切り出しが失敗した場合も、登録件数を記録に残す。
    repro_fail(state, error)
    stop(error)
  }

  tryCatch({
    missing <- inputs[!file.exists(inputs)]
    if (length(missing)) {
      stop("入力ファイルがありません: ", paste(missing, collapse = ", "), call. = FALSE)
    }
    state$ledger$database <- odbc_settings()$database
    if (!is.null(parameters$table)) {
      state$ledger$table <- workbench_quote_name(parameters$table)
      state$ledger$registered_rows <- workbench_register_csv(
        parameters$csv, parameters$table, create_sql = parameters$create
      )
    }
    if (!is.null(parameters$sql)) {
      state$ledger$sql_batches <- workbench_run_sql(parameters$sql)
    }
    if (!is.null(parameters$select)) {
      # --- 同じ出力名を指定しても、実行ごとに CSV と記録が残る ---
      out <- file.path(dirname(parameters$out), state$run_id, basename(parameters$out))
      workbench_extract(parameters$select, out, run_id = state$run_id)
      state$artifacts <- c(out, workbench_record_path(out))
    }
  }, error = failed, interrupt = failed)
  repro_finish(state)
}

if (sys.nframe() == 0L) {
  args <- commandArgs(trailingOnly = TRUE)
  if (length(args) == 2L && identical(args[[1L]], "render")) {
    repro_render(args[[2L]])
  } else {
    workbench_run_command(if (length(args)) args[[1L]] else "", args[-1L])
  }
}
