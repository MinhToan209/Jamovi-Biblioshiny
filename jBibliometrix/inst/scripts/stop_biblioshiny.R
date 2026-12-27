#!/usr/bin/env Rscript
# Stop only a jBibliometrix-managed Biblioshiny process recorded in the user
# data directory. Unrelated processes and PID-reused processes are never killed.

`%||%` <- function(x, y) if (is.null(x) || !length(x)) y else x

parse_stop_args <- function(args) {
  out <- list()
  for (arg in args) {
    if (!grepl("^--(data-dir|timeout)=", arg)) {
      stop("Usage: stop_biblioshiny.R [--data-dir=PATH] [--timeout=SECONDS]", call. = FALSE)
    }
    key <- sub("^--([^=]+)=.*$", "\\1", arg)
    value <- sub("^--[^=]+=", "", arg)
    out[[key]] <- value
  }
  out
}

args <- tryCatch(parse_stop_args(commandArgs(trailingOnly = TRUE)),
                 error = function(e) e)
if (inherits(args, "error")) {
  message("jBibliometrix stop error: ", conditionMessage(args))
  quit(save = "no", status = 2L)
}

data_dir <- trimws(args[["data-dir"]] %||% "")
if (!nzchar(data_dir)) {
  override <- Sys.getenv("JBIBLIOMETRIX_DATA_DIR", "")
  data_dir <- if (nzchar(override)) path.expand(override) else tools::R_user_dir("jBibliometrix", "data")
}
state_path <- file.path(path.expand(data_dir), "biblioshiny_state.json")
timeout <- suppressWarnings(as.numeric(args[["timeout"]] %||% "5"))
if (!is.finite(timeout) || timeout < 0.2) timeout <- 5

if (!file.exists(state_path)) {
  cat("No managed Biblioshiny session metadata found at ", state_path, "\n", sep = "")
  quit(save = "no", status = 0L)
}
if (!requireNamespace("jsonlite", quietly = TRUE)) {
  message("jBibliometrix stop error: the 'jsonlite' package is required.")
  quit(save = "no", status = 2L)
}

state <- tryCatch(
  jsonlite::fromJSON(paste(readLines(state_path, warn = FALSE), collapse = "\n"),
                     simplifyVector = FALSE),
  error = function(e) NULL
)
if (is.null(state) || !is.list(state)) {
  unlink(state_path, force = TRUE)
  cat("Removed corrupt stale session metadata; no process was killed.\n")
  quit(save = "no", status = 0L)
}

pid <- suppressWarnings(as.integer(state$pid %||% NA_integer_))
token <- trimws(as.character(state$instanceToken %||% ""))
if (length(token) == 0) token <- ""

process_alive <- function(pid) {
  if (is.na(pid) || pid <= 0L) return(FALSE)
  if (requireNamespace("ps", quietly = TRUE)) {
    return(tryCatch(ps::ps_is_running(ps::ps_handle(pid)), error = function(e) FALSE))
  }
  tryCatch({
    tools::pskill(pid, signal = 0L)
    TRUE
  }, error = function(e) FALSE, warning = function(w) FALSE)
}

process_cmdline <- function(pid) {
  if (requireNamespace("ps", quietly = TRUE)) {
    out <- tryCatch(as.character(ps::ps_cmdline(ps::ps_handle(pid))),
                    error = function(e) character())
    if (length(out)) return(out)
  }
  if (!identical(Sys.info()[["sysname"]], "Windows")) {
    out <- tryCatch(system2("ps", c("-p", as.character(pid), "-o", "command="),
                            stdout = TRUE, stderr = FALSE),
                    error = function(e) character())
    return(trimws(out[nzchar(trimws(out))]))
  }
  character()
}

state_matches <- function() {
  if (is.na(pid) || pid <= 0L || nchar(token) < 8L) return(FALSE)
  if (!process_alive(pid)) return(FALSE)
  cmd <- process_cmdline(pid)
  length(cmd) > 0 && any(grepl(token, cmd, fixed = TRUE))
}

if (!state_matches()) {
  if (process_alive(pid)) {
    cat("Refusing to stop PID ", pid,
        ": it is alive but does not match the saved instance token. ",
        "Removing stale metadata only.\n", sep = "")
  } else {
    cat("Saved process PID ", pid, " is no longer running. Removing stale metadata.\n", sep = "")
  }
  unlink(state_path, force = TRUE)
  quit(save = "no", status = 0L)
}

cat("Stopping managed Biblioshiny process PID ", pid, "...\n", sep = "")
killed <- tryCatch({
  if (requireNamespace("ps", quietly = TRUE)) {
    ps::ps_kill(ps::ps_handle(pid), grace = as.integer(timeout * 1000))
  } else {
    tools::pskill(pid, signal = 15L)
    deadline <- proc.time()[["elapsed"]] + timeout
    while (process_alive(pid) && proc.time()[["elapsed"]] < deadline) Sys.sleep(0.1)
    if (process_alive(pid)) tools::pskill(pid, signal = 9L)
  }
  TRUE
}, error = function(e) e)
if (inherits(killed, "error")) {
  message("Could not stop PID ", pid, ": ", conditionMessage(killed))
  quit(save = "no", status = 1L)
}
deadline <- proc.time()[["elapsed"]] + timeout + 1
while (process_alive(pid) && state_matches() && proc.time()[["elapsed"]] < deadline) {
  Sys.sleep(0.1)
}
if (process_alive(pid) && state_matches()) {
  message("Timed out waiting for PID ", pid, " to stop.")
  quit(save = "no", status = 1L)
}
# Re-read before removing metadata so a newly launched session is not clobbered.
current <- tryCatch(
  jsonlite::fromJSON(paste(readLines(state_path, warn = FALSE), collapse = "\n"),
                     simplifyVector = FALSE),
  error = function(e) NULL
)
if (is.list(current) && identical(trimws(as.character(current$instanceToken %||% "")), token)) {
  unlink(state_path, force = TRUE)
}
cat("Stopped managed Biblioshiny process PID ", pid, ".\n", sep = "")
