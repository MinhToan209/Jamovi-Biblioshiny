#!/usr/bin/env Rscript
# Standalone launcher for the customized Biblioshiny app.
# Started by jBibliometrix in an independent Rscript process. It never embeds
# Shiny in jamovi and never launches the browser itself.

`%||%` <- function(x, y) if (is.null(x) || !length(x)) y else x

parse_launch_args <- function(args) {
  allowed <- c(
    "host", "port", "library", "max-upload-mb", "instance-token"
  )
  out <- list()
  for (arg in args) {
    if (!grepl("^--[A-Za-z0-9-]+=", arg)) {
      stop("Malformed launcher argument (expected --key=value): ", arg, call. = FALSE)
    }
    key <- sub("^--([^=]+)=.*$", "\\1", arg)
    value <- sub("^--[^=]+=", "", arg)
    if (!key %in% allowed) {
      stop("Unknown launcher argument: --", key, call. = FALSE)
    }
    out[[key]] <- value
  }
  out
}

launcher_fail <- function(...) {
  message("jBibliometrix launcher error: ", paste0(..., collapse = ""))
  quit(save = "no", status = 1L)
}

args <- tryCatch(parse_launch_args(commandArgs(trailingOnly = TRUE)),
                 error = function(e) e)
if (inherits(args, "error")) launcher_fail(conditionMessage(args))

required_keys <- c("host", "port", "library", "instance-token")
missing_keys <- required_keys[!vapply(required_keys, function(k) nzchar(args[[k]] %||% ""), logical(1))]
if (length(missing_keys)) {
  launcher_fail("Missing required launcher arguments: ",
                paste(paste0("--", missing_keys), collapse = ", "))
}

host <- trimws(args[["host"]])
port <- suppressWarnings(as.integer(args[["port"]]))
if (!nzchar(host) || !grepl("^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$", host)) {
  launcher_fail("Invalid host: ", host)
}
if (is.na(port) || port < 1L || port > 65535L) {
  launcher_fail("Invalid port: ", args[["port"]])
}
max_upload <- suppressWarnings(as.numeric(args[["max-upload-mb"]] %||% "500"))
if (!is.finite(max_upload) || max_upload < 1) {
  launcher_fail("Invalid max upload size: ", args[["max-upload-mb"]])
}
library_path <- path.expand(trimws(args[["library"]]))
if (!dir.exists(library_path)) {
  launcher_fail(
    "Dedicated R library does not exist: ", library_path,
    ". Run setup_dependencies.R from jBibliometrix first."
  )
}
token <- trimws(args[["instance-token"]])
if (nchar(token) < 8L) launcher_fail("Missing or invalid instance token.")

cat("jBibliometrix launcher starting\n")
cat("PID: ", Sys.getpid(), "\n", sep = "")
cat("Instance token: ", token, "\n", sep = "")
cat("Host: ", host, " | Port: ", port, "\n", sep = "")
cat("Dedicated library: ", library_path, "\n", sep = "")
cat("R: ", R.version.string, "\n", sep = "")
flush.console()

existing_libs <- .libPaths()
existing_libs <- vapply(existing_libs, normalizePath, character(1),
                        winslash = "/", mustWork = FALSE)
existing_libs <- existing_libs[!grepl("(^|/)modules/base/R/?$", existing_libs)]
.libPaths(unique(c(normalizePath(library_path, winslash = "/", mustWork = FALSE),
                   existing_libs)))

options(
  shiny.host = host,
  shiny.port = port,
  shiny.maxRequestSize = max_upload * 1024^2
)

# The web application owns its Biblio AI settings. The managed marker only
# disables upstream install.packages() fallback during module startup.
Sys.setenv(JBIBLIOMETRIX_MANAGED_APP = "1")

if (!requireNamespace("shiny", quietly = TRUE)) {
  launcher_fail("The 'shiny' package is not available in the selected R runtime/library.")
}
if (!requireNamespace("bibliometrix", quietly = TRUE)) {
  launcher_fail(
    "The customized 'bibliometrix' package is not installed in ",
    library_path, " or the selected R libraries. Run setup_dependencies.R."
  )
}
app_dir <- system.file("biblioshiny", package = "bibliometrix")
biblio_ai <- file.path(app_dir, "biblioAI.R")
if (!nzchar(app_dir) || !dir.exists(app_dir) || !file.exists(biblio_ai) ||
    !any(grepl("ollama_ai <- function", readLines(biblio_ai, warn = FALSE), fixed = TRUE))) {
  launcher_fail(
    "The installed bibliometrix package does not contain the customized ",
    "Ollama-enabled Biblioshiny app. Install the pinned source with setup_dependencies.R."
  )
}

cat("Launching bibliometrix::biblioshiny(host = ", host, ", port = ", port,
    ", launch.browser = FALSE, maxUploadSize = ", max_upload, ")\n", sep = "")
flush.console()

status <- tryCatch({
  bibliometrix::biblioshiny(
    host = host,
    port = port,
    launch.browser = FALSE,
    maxUploadSize = max_upload
  )
  0L
}, error = function(e) {
  message("Biblioshiny failed to start or stopped with an error: ", conditionMessage(e))
  1L
})
if (status != 0L) quit(save = "no", status = status)
