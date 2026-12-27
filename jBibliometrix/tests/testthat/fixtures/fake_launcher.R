#!/usr/bin/env Rscript
# Fake standalone launcher used by process-manager tests. It deliberately does
# not load shiny/bibliometrix; it only exercises jBibliometrix process handling.

`%||%` <- function(x, y) if (is.null(x) || !length(x)) y else x

parse_kv <- function(args) {
  out <- list()
  for (arg in args) {
    if (grepl("^--[A-Za-z0-9-]+=", arg)) {
      key <- sub("^--([^=]+)=.*$", "\\1", arg)
      out[[key]] <- sub("^--[^=]+=", "", arg)
    }
  }
  out
}

args <- commandArgs(trailingOnly = TRUE)
kv <- parse_kv(args)
host <- kv[["host"]] %||% "127.0.0.1"
port <- as.integer(kv[["port"]] %||% "0")
mode <- Sys.getenv("JBIB_FAKE_MODE", "ok")
record <- Sys.getenv("JBIB_FAKE_RECORD", "")
if (nzchar(record)) {
  writeLines(c(
    paste0("PID=", Sys.getpid()),
    paste0("TOKEN=", kv[["instance-token"]] %||% ""),
    paste0("ARGS=", paste(args, collapse = "\n")),
    paste0("MANAGED_APP_ENV=", Sys.getenv("JBIBLIOMETRIX_MANAGED_APP", unset = "")),
    paste0("R_LIBS=", Sys.getenv("R_LIBS", unset = "")),
    paste0("R_HOME=", Sys.getenv("R_HOME", unset = "")),
    paste0("JAMOVI_MODULES_PATH=", Sys.getenv("JAMOVI_MODULES_PATH", unset = ""))
  ), record)
}
cat("fake launch args:", paste(args, collapse = " | "), "\n")
flush.console()

if (identical(mode, "exit")) {
  message("fake startup failure: simulated immediate exit")
  quit(save = "no", status = 1L)
}
if (identical(mode, "sleep") || identical(mode, "no_response")) {
  Sys.sleep(120)
  quit(save = "no", status = 0L)
}
if (!requireNamespace("httpuv", quietly = TRUE)) {
  message("httpuv is required for the jBibliometrix fake launcher")
  quit(save = "no", status = 2L)
}
if (is.na(port) || port <= 0L) {
  message("Invalid fake launcher port")
  quit(save = "no", status = 2L)
}

app <- list(call = function(req) {
  list(
    status = 200L,
    headers = list("Content-Type" = "text/html; charset=utf-8"),
    body = paste0("<!doctype html><html><body>fake biblioshiny pid=", Sys.getpid(), "</body></html>")
  )
})
server <- httpuv::startServer(host, port, app)
cat("FAKE_LAUNCHER_READY port=", port, " pid=", Sys.getpid(), "\n", sep = "")
flush.console()
repeat {
  httpuv::service(50)
  Sys.sleep(0.01)
}
