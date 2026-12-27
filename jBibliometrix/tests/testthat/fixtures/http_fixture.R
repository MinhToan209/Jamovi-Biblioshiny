#!/usr/bin/env Rscript
# Local, offline HTTP fixture used by jBibliometrix tests and manual smoke tests.
# Modes: biblioshiny (default), ollama, unavailable.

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

kv <- parse_kv(commandArgs(trailingOnly = TRUE))
host <- kv[["host"]] %||% "127.0.0.1"
port <- as.integer(kv[["port"]] %||% "0")
mode <- kv[["mode"]] %||% "biblioshiny"
delay <- as.numeric(kv[["delay"]] %||% "0")
record <- Sys.getenv("JBIB_FIXTURE_RECORD", "")

if (!nzchar(record)) record <- Sys.getenv("JBIB_FAKE_RECORD", "")
if (nzchar(record)) {
  writeLines(c(
    paste0("ARGS=", paste(commandArgs(trailingOnly = TRUE), collapse = "\n")),
    paste0("SHINY_MAX_REQUEST_SIZE=", getOption("shiny.maxRequestSize", ""))
  ), record)
}
if (delay > 0) Sys.sleep(delay)
if (identical(mode, "unavailable")) {
  Sys.sleep(60)
  quit(save = "no", status = 0L)
}
if (!requireNamespace("httpuv", quietly = TRUE)) {
  message("httpuv is required for the jBibliometrix HTTP fixture")
  quit(save = "no", status = 2L)
}
if (is.na(port) || port <= 0L) {
  message("Invalid fixture port")
  quit(save = "no", status = 2L)
}

app <- list(call = function(req) {
  path <- req$PATH_INFO %||% "/"
  if (identical(path, "/api/tags")) {
    if (identical(mode, "ollama")) {
      return(list(
        status = 200L,
        headers = list("Content-Type" = "application/json"),
        body = '{"models":[{"name":"fixture-model:latest","model":"fixture-model:latest","size":123}]}'
      ))
    }
    return(list(status = 404L, headers = list("Content-Type" = "application/json"),
                body = '{"error":"not found"}'))
  }
  if (identical(path, "/fail")) {
    return(list(status = 500L, headers = list("Content-Type" = "text/plain"), body = "fixture failure"))
  }
  list(
    status = 200L,
    headers = list("Content-Type" = "text/html; charset=utf-8"),
    body = paste0("<!doctype html><html><body>jBibliometrix fixture (", mode, ")</body></html>")
  )
})

server <- httpuv::startServer(host, port, app)
cat("FIXTURE_READY port=", port, " mode=", mode, "\n", sep = "")
flush.console()
repeat {
  httpuv::service(50)
  Sys.sleep(0.01)
}
