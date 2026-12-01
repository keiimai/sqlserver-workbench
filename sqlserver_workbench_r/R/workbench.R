# --- 作業台の SQL 実行・CSV 登録・切り出し（../../README.md「使い方」）---

# --- SQL を UTF-8 で読む。BOM を外し、改行を LF にそろえる（../../README.md「SQL のファイルを流す」）---
workbench_read_text <- function(path) {
  .workbench_sql_text(.workbench_read_bytes(path))
}

.workbench_read_bytes <- function(path) {
  if (!file.exists(path)) stop("ファイルがありません: ", path, call. = FALSE)
  readBin(path, "raw", n = file.info(path)$size)
}

.workbench_utf8 <- function(bytes) {
  if (length(bytes) >= 3L && identical(bytes[1:3], as.raw(c(0xef, 0xbb, 0xbf)))) {
    bytes <- bytes[-(1:3)]
  }
  text <- rawToChar(bytes)
  Encoding(text) <- "UTF-8"
  if (!validUTF8(text)) stop("ファイルを UTF-8 で保存してください。", call. = FALSE)
  text
}

.workbench_sql_text <- function(bytes) gsub("\r\n?", "\n", .workbench_utf8(bytes))

# --- SQL の引用部分とコメントを、行と文字の位置を保ったまま空白にする（../../README.md「SQL のファイルを流す」）---
.workbench_sql_code <- function(text) {
  chars <- strsplit(text, "", fixed = TRUE)[[1L]]
  matches <- gregexpr("--|/\\*|\\*/|'|\"|\\[|\\]|\n", text, perl = TRUE)
  tokens <- regmatches(text, matches)[[1L]]
  quote <- ""
  depth <- 0L
  line_comment <- FALSE
  start <- 0L
  escaped <- 0L
  mask <- function(end) {
    span <- seq.int(start, end)
    chars[span[chars[span] != "\n"]] <<- " "
  }
  for (i in seq_along(tokens)) {
    token <- tokens[[i]]
    pos <- matches[[1L]][[i]]
    if (line_comment) {
      if (token == "\n") {
        mask(pos - 1L)
        line_comment <- FALSE
      }
    } else if (nzchar(quote)) {
      if (token == quote && pos != escaped) {
        if (pos < length(chars) && chars[[pos + 1L]] == quote) {
          escaped <- pos + 1L
        } else {
          mask(pos)
          quote <- ""
        }
      }
    } else if (depth > 0L) {
      if (token == "/*") depth <- depth + 1L
      if (token == "*/") {
        depth <- depth - 1L
        if (depth == 0L) mask(pos + 1L)
      }
    } else if (token == "--") {
      start <- pos
      line_comment <- TRUE
    } else if (token == "/*") {
      start <- pos
      depth <- 1L
    } else if (token %in% c("'", '"', "[")) {
      start <- pos
      quote <- if (token == "[") "]" else token
    }
  }
  if (nzchar(quote) || depth > 0L) {
    stop("SQL の引用符かブロックコメントが閉じていません。", call. = FALSE)
  }
  if (line_comment) mask(length(chars))
  paste0(chars, collapse = "")
}

.workbench_sql_tokens <- function(code) {
  code <- toupper(code)
  regmatches(code, gregexpr("[\\p{L}\\p{N}_@$#]+|[();]", code, perl = TRUE))[[1L]]
}

# --- 引用符やコメントの外にある GO だけの行で SQL をバッチに分ける（../../README.md「SQL のファイルを流す」）---
workbench_split_batches <- function(text) {
  lines <- strsplit(text, "\n", fixed = TRUE)[[1L]]
  code <- strsplit(.workbench_sql_code(text), "\n", fixed = TRUE)[[1L]]
  # 元の行と空白化した行を照合し、引用部分の中にある GO の行を区切りから外す。
  separators <- lines == code & grepl("^[[:space:]]*GO[[:space:]]*$", code, ignore.case = TRUE)
  batches <- character()
  current <- character()
  for (i in seq_along(lines)) {
    if (separators[[i]]) {
      batches <- c(batches, paste(current, collapse = "\n"))
      current <- character()
    } else {
      current <- c(current, lines[[i]])
    }
  }
  batches <- c(batches, paste(current, collapse = "\n"))
  batches <- trimws(batches)
  batches[nzchar(batches)]
}

.workbench_file_batches <- function(path) {
  batches <- workbench_split_batches(workbench_read_text(path))
  if (!length(batches)) stop("SQL が空です: ", path, call. = FALSE)
  batches
}

.workbench_execute_batches <- function(connection, batches) {
  for (batch in batches) DBI::dbExecute(connection, batch)
}

.workbench_transaction_tokens <- c("COMMIT", "ROLLBACK", "TRAN", "TRANSACTION",
                                   "IMPLICIT_TRANSACTIONS", "EXEC", "EXECUTE")
.workbench_non_query_tokens <- c(
  .workbench_transaction_tokens,
  "ALTER", "BACKUP", "BEGIN", "BREAK", "BULK", "CHECKPOINT", "CLOSE", "CREATE", "DBCC",
  "DEALLOCATE", "DECLARE", "DELETE", "DENY", "DISABLE", "DROP", "ENABLE", "GOTO", "GRANT",
  "IF", "INSERT", "INTO", "KILL", "MERGE", "OPEN", "OPENQUERY", "OPENROWSET", "OPENDATASOURCE",
  "PRINT", "RAISERROR", "RECONFIGURE", "RESTORE", "RETURN", "REVERT", "REVOKE", "SAVE", "SET",
  "SHUTDOWN", "THROW", "TRUNCATE", "UPDATE", "UPDATETEXT", "USE", "WAITFOR", "WHILE", "WRITETEXT"
)

# --- 実行前に SELECT 1 文の形を検査する。CTE と集合演算を含められる（../../README.md「切り出す」）---
.workbench_check_select <- function(batch, path) {
  error <- paste0("切り出しには、データを変更しない SELECT を 1 文だけ指定してください: ", path)
  code <- trimws(.workbench_sql_code(batch), whitespace = "[ \t\r\n;]")
  tokens <- .workbench_sql_tokens(code)
  if (!length(tokens) || !tokens[[1L]] %in% c("SELECT", "WITH") ||
      any(tokens %in% c(";", .workbench_non_query_tokens)) ||
      grepl("\\bNEXT\\s+VALUE\\s+FOR\\b", code, ignore.case = TRUE, perl = TRUE)) {
    stop(error, call. = FALSE)
  }
  # CTE や副問い合わせの中の SELECT は数えず、括弧の外にある 2 つ目以降の SELECT には集合演算を求める。
  depth <- cumsum((tokens == "(") - (tokens == ")"))
  select <- which(tokens == "SELECT" & depth == 0L)
  if (!length(select)) stop(error, call. = FALSE)
  for (i in select[-1L]) {
    previous <- i - if (tokens[[i - 1L]] == "ALL") 2L else 1L
    if (!tokens[[previous]] %in% c("UNION", "INTERSECT", "EXCEPT")) stop(error, call. = FALSE)
  }
}

# --- テーブル名を [schema].[table] にする。スキーマを省くと dbo を使う（../../README.md「登録する」）---
workbench_quote_name <- function(name) {
  parts <- strsplit(paste0(name, "."), ".", fixed = TRUE)[[1L]]
  if (length(parts) == 1L) parts <- c("dbo", parts)
  if (length(parts) != 2L || !all(nzchar(parts))) {
    stop("テーブルの名前は「テーブル」か「スキーマ.テーブル」にしてください: ", name, call. = FALSE)
  }
  paste0("[", gsub("]", "]]", parts, fixed = TRUE), "]", collapse = ".")
}

# --- SQL の各バッチを同じ接続で順に実行し、バッチ数を返す（../../README.md「SQL のファイルを流す」）---
workbench_run_sql <- function(path, database = NULL) {
  batches <- .workbench_file_batches(path)
  connection <- odbc_connect(database)
  on.exit(DBI::dbDisconnect(connection), add = TRUE)
  .workbench_execute_batches(connection, batches)
  message("[workbench] 流しました: ", path, "（", length(batches), " 個の塊）")
  invisible(length(batches))
}

# --- CSV の列名・列数・引用符を検査し、文字として読む。空の欄は欠損にする（../../README.md「登録する」）---
workbench_read_csv <- function(path) {
  text <- .workbench_utf8(.workbench_read_bytes(path))
  if (nzchar(text) && !grepl("[\r\n]\\z", text, perl = TRUE)) text <- paste0(text, "\n")
  # \G で直前の欄の続きから読む。引用符が壊れた箇所を飛ばさず検出できる。
  pattern <- '\\G(?:"(?:[^"]++|"")*+"|[^",\\r\\n][^,\\r\\n]*|)(?:,|\\r\\n|\\r|\\n)'
  fields <- regmatches(text, gregexpr(pattern, text, perl = TRUE))[[1L]]
  if (sum(nchar(fields)) != nchar(text)) {
    stop("CSV の引用符の書き方が正しくありません: ", path, call. = FALSE)
  }
  ends <- which(grepl("[\r\n]\\z", fields, perl = TRUE))
  widths <- diff(c(0L, ends))
  blank <- widths == 1L & fields[ends] %in% c("\r", "\n", "\r\n")
  widths[blank] <- 0L
  values <- sub("(,|\r\n|\r|\n)\\z", "", fields, perl = TRUE)
  quoted <- startsWith(values, '"')
  values[quoted] <- gsub('""', '"', substring(values[quoted], 2L, nchar(values[quoted]) - 1L),
                         fixed = TRUE)
  columns <- if (length(widths)) values[seq_len(widths[[1L]])] else character()
  if (!length(columns) || !all(nzchar(columns))) {
    stop("CSV の 1 行目に、空でない列名を並べてください: ", path, call. = FALSE)
  }
  if (anyDuplicated(tolower(columns)) > 0L) stop("CSV に同じ列名があります: ", path, call. = FALSE)
  if (any(widths[-1L] != length(columns))) {
    stop("CSV の行の列数が列名と一致しません: ", path, call. = FALSE)
  }
  rows <- values[-seq_along(columns)]
  rows[rows == ""] <- NA_character_
  data <- as.data.frame(matrix(rows, ncol = length(columns), byrow = TRUE),
                        optional = TRUE, stringsAsFactors = FALSE)
  names(data) <- columns
  data
}

# --- CSV を検証してから、テーブルの準備と行の登録を同じトランザクションで行う（../../README.md「登録する」）---
workbench_register_csv <- function(csv, table, database = NULL, create_sql = NULL) {
  data <- workbench_read_csv(csv)
  target <- workbench_quote_name(table)
  batches <- if (is.null(create_sql)) character() else .workbench_file_batches(create_sql)
  # 登録が失敗したらテーブルの準備も取り消せるよう、作成用 SQL がトランザクションを操作するのを防ぐ。
  for (batch in batches) {
    if (any(.workbench_sql_tokens(.workbench_sql_code(batch)) %in% .workbench_transaction_tokens)) {
      stop("テーブル作成用の SQL にはトランザクション操作や EXEC を含められません。", call. = FALSE)
    }
  }
  columns <- paste0("[", gsub("]", "]]", names(data), fixed = TRUE), "]", collapse = ", ")
  marks <- paste(rep("?", ncol(data)), collapse = ", ")
  sql <- paste0("INSERT INTO ", target, " (", columns, ") VALUES (", marks, ")")
  if (nrow(data) > 0L || length(batches)) {
    connection <- odbc_connect(database)
    on.exit(DBI::dbDisconnect(connection), add = TRUE)
    DBI::dbWithTransaction(connection, {
      .workbench_execute_batches(connection, batches)
      if (nrow(data) > 0L) DBI::dbExecute(connection, sql, params = unname(as.list(data)))
    })
  }
  message("[workbench] 登録しました: ", target, " に ", nrow(data), " 行")
  invisible(nrow(data))
}

# --- ファイルの SHA-256 を返す（../../README.md「切り出す」）---
workbench_sha256 <- function(path) digest::digest(path, algo = "sha256", file = TRUE)

# --- CSV の隣に置く記録のパスを返す（../../README.md「切り出す」）---
workbench_record_path <- function(out) {
  paste0(sub("\\.csv$", "", out, ignore.case = TRUE), ".record.yaml")
}

.workbench_root <- function() {
  directory <- getwd()
  repeat {
    if (file.exists(file.path(directory, "wb"))) return(directory)
    parent <- dirname(directory)
    if (parent == directory) return(getwd())
    directory <- parent
  }
}

# --- 同じ保存先への書き込みを直列化し、CSV を保存できなければ記録を戻す（../../README.md「切り出す」）---
.workbench_publish_extract <- function(stage, out, record_path) {
  directory <- normalizePath(dirname(out), mustWork = TRUE)
  output <- file.path(directory, basename(out))
  record <- file.path(directory, basename(record_path))
  root <- paste0(normalizePath(dirname(dirname(stage)), mustWork = TRUE), "/")
  # 作業台内の保存先は相対パスで識別し、マウント先が変わっても R と Python で同じロック名を使う。
  key <- if (startsWith(record, root)) substring(record, nchar(root) + 1L) else record
  digest <- digest::digest(enc2utf8(key), algo = "sha256", serialize = FALSE)
  lock <- file.path(dirname(stage), paste0("extract-", digest, ".lock"))
  if (!dir.create(lock, showWarnings = FALSE)) {
    stop("同じ成果物を保存中か、保存先のロックを作成できません: ", record_path, call. = FALSE)
  }
  on.exit(unlink(lock, recursive = TRUE), add = TRUE)
  for (target in c(output, record)) {
    if (isTRUE(nzchar(Sys.readlink(target), keepNA = TRUE)) ||
        (file.exists(target) && !file_test("-f", target))) {
      stop("出力先に通常のファイルを置けません: ", target, call. = FALSE)
    }
  }
  # 記録を先に置く。記録の保存に失敗しても既存の CSV は残り、CSV の保存に失敗したら記録を戻せる。
  backup <- file.path(stage, "previous.yaml")
  if (file.exists(record) && !file.copy(record, backup, copy.date = TRUE)) {
    stop("以前の記録を退避できません: ", record_path, call. = FALSE)
  }
  if (!suppressWarnings(file.rename(file.path(stage, "record.yaml"), record))) {
    unlink(backup)
    stop("実行記録を保存できません: ", record_path, call. = FALSE)
  }
  if (!suppressWarnings(file.rename(file.path(stage, "extract.csv"), output))) {
    restored <- if (file.exists(backup)) {
      suppressWarnings(file.rename(backup, record))
    } else {
      unlink(record) == 0L
    }
    if (!restored) stop("CSV を保存できず、記録の復元にも失敗しました: ", stage, call. = FALSE)
    stop("CSV を保存できません: ", out, call. = FALSE)
  }
  unlink(backup)
}

# --- SELECT 1 文で切り出し、CSV と実行記録を保存する（../../README.md「切り出す」）---
workbench_extract <- function(sql_file, out, database = NULL, params = NULL, run_id = NULL) {
  # 実行した SQL の出所を記録できるよう、実行用の文字列と SHA-256 を同じ元バイト列から作る。
  sql_data <- .workbench_read_bytes(sql_file)
  batches <- workbench_split_batches(.workbench_sql_text(sql_data))
  if (length(batches) != 1L) {
    stop("切り出しの SQL は、GO で分けない 1 つの SELECT にしてください: ", sql_file, call. = FALSE)
  }
  .workbench_check_select(batches[[1L]], sql_file)
  data <- odbc_query(batches[[1L]], database = database, params = params)
  dir.create(dirname(out), recursive = TRUE, showWarnings = FALSE)
  scratch <- file.path(.workbench_root(), "_tmp")
  dir.create(scratch, showWarnings = FALSE, mode = "0700")
  stage <- tempfile("extract-", tmpdir = scratch)
  if (!dir.create(stage, showWarnings = FALSE, mode = "0700")) {
    stop("切り出しの作業フォルダを作成できません: ", scratch, call. = FALSE)
  }
  # 記録の復元に失敗した場合は、手動で復元できるよう退避ファイルを残す。
  on.exit(if (!file.exists(file.path(stage, "previous.yaml"))) unlink(stage, recursive = TRUE),
          add = TRUE)
  staged_csv <- file.path(stage, "extract.csv")
  contract_write_csv(data, staged_csv)
  version <- odbc_server_version()
  record <- list(
    time = odbc_now("%Y-%m-%d %H:%M:%S"),
    language = "R",
    sql_file = sql_file,
    sql_sha256 = digest::digest(sql_data, algo = "sha256", serialize = FALSE),
    database = if (is.null(database)) odbc_settings()$database else database,
    rows = nrow(data),
    columns = as.list(names(data)),
    output = out,
    output_sha256 = workbench_sha256(staged_csv),
    sql_server_version = version$sql_server_version,
    sql_server_edition = version$sql_server_edition
  )
  if (!is.null(run_id)) record$run_id <- run_id
  record_path <- workbench_record_path(out)
  yaml::write_yaml(record, file.path(stage, "record.yaml"), fileEncoding = "UTF-8")
  suspendInterrupts(.workbench_publish_extract(stage, out, record_path))
  message("[workbench] 切り出しました: ", out, "（", nrow(data), " 行。記録: ", record_path, "）")
  invisible(out)
}
