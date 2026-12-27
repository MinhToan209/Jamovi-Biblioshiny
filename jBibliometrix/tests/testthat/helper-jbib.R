# Shared helpers for jBibliometrix automated tests.

with_env <- function(vars, code) {
  nms <- names(vars)
  old <- lapply(nms, function(nm) Sys.getenv(nm, unset = NA_character_))
  names(old) <- nms
  on.exit({
    for (nm in nms) {
      if (is.na(old[[nm]])) Sys.unsetenv(nm)
      else do.call(Sys.setenv, stats::setNames(list(old[[nm]]), nm))
    }
  }, add = TRUE)
  do.call(Sys.setenv, stats::setNames(as.list(as.character(vars)), nms))
  force(code)
}

rscript_bin <- function() {
  r <- Sys.which("Rscript")
  if (!nzchar(r)) r <- "/usr/local/bin/Rscript"
  normalizePath(r, winslash = "/", mustWork = FALSE)
}

temp_data_dir <- function() {
  td <- tempfile("jbib-data-")
  dir.create(td, recursive = TRUE, showWarnings = FALSE)
  td
}

free_port <- function() {
  for (i in seq_len(100)) {
    candidate <- sample(49152:60000, 1L)
    con <- tryCatch(
      suppressWarnings(socketConnection("127.0.0.1", candidate, open = "r+",
                                        timeout = 0.1, blocking = TRUE)),
      error = function(e) NULL
    )
    if (is.null(con)) return(candidate)
    try(close(con), silent = TRUE)
  }
  stop("Could not find a free local port for the test.")
}

package_source_root <- function() {
  candidates <- unique(c(".", "..", "../..", "../../..", "../../../..",
                         "jBibliometrix", file.path("..", "jBibliometrix")))
  for (candidate in candidates) {
    desc <- file.path(candidate, "DESCRIPTION")
    if (!file.exists(desc)) next
    first <- tryCatch(readLines(desc, warn = FALSE, n = 1), error = function(e) "")
    if (grepl("^Package:\\s*jBibliometrix\\s*$", first)) {
      return(normalizePath(candidate, winslash = "/", mustWork = TRUE))
    }
  }
  NULL
}

fixture_file <- function(name) {
  candidates <- c(
    file.path("fixtures", name),
    file.path("tests", "testthat", "fixtures", name),
    file.path("jBibliometrix", "tests", "testthat", "fixtures", name)
  )
  hits <- candidates[file.exists(candidates)]
  if (!length(hits)) stop("Fixture not found: ", name)
  normalizePath(hits[1], winslash = "/", mustWork = TRUE)
}

wait_until <- function(predicate, timeout = 10, interval = 0.05) {
  deadline <- proc.time()[["elapsed"]] + timeout
  repeat {
    if (isTRUE(predicate())) return(TRUE)
    if (proc.time()[["elapsed"]] >= deadline) return(FALSE)
    Sys.sleep(interval)
  }
}

start_http_fixture <- function(mode = "biblioshiny", port = free_port(), host = "127.0.0.1",
                               delay = 0) {
  out <- tempfile(fileext = ".out.log")
  err <- tempfile(fileext = ".err.log")
  proc <- processx::process$new(
    command = rscript_bin(),
    args = c(
      "--vanilla", fixture_file("http_fixture.R"),
      paste0("--host=", host),
      paste0("--port=", port),
      paste0("--mode=", mode),
      paste0("--delay=", delay)
    ),
    stdin = NULL,
    stdout = out,
    stderr = err,
    cleanup = TRUE
  )
  url <- paste0("http://", host, ":", port)
  ready <- wait_until(function() {
    if (!proc$is_alive()) return(FALSE)
    isTRUE(http_ready(url, timeout = 0.3)$ok)
  }, timeout = 15, interval = 0.1)
  if (!ready) {
    alive <- proc$is_alive()
    try(proc$kill(), silent = TRUE)
    logs <- paste(c(
      if (file.exists(out)) readLines(out, warn = FALSE) else character(),
      if (file.exists(err)) readLines(err, warn = FALSE) else character()
    ), collapse = "\n")
    stop("HTTP fixture did not become ready (alive=", alive, "). Logs:\n", logs)
  }
  list(proc = proc, port = port, host = host, url = url, out = out, err = err,
       stop = function() {
         if (proc$is_alive()) proc$kill()
         try(proc$wait(timeout = 2000), silent = TRUE)
       })
}

make_fake_root <- function(version = "5.4.1.9001",
                           commit = "56574a42cf60dcce5a8cec848f3210b4fe73c146") {
  root <- tempfile("jbib-root-")
  dir.create(file.path(root, "scripts"), recursive = TRUE)
  dir.create(file.path(root, "biblioshiny_ollama"), recursive = TRUE)
  file.copy(fixture_file("fake_launcher.R"),
            file.path(root, "scripts", "launch_biblioshiny.R"),
            overwrite = TRUE)
  writeLines(c(
    "Package: bibliometrix",
    paste0("Version: ", version),
    "License: GPL-3"
  ), file.path(root, "biblioshiny_ollama", "DESCRIPTION"))
  writeLines(c(
    "Repository: https://github.com/MinhToan209/biblioshiny_ollama",
    paste0("Commit: ", commit),
    "Package: bibliometrix",
    paste0("PackageVersion: ", version)
  ), file.path(root, "UPSTREAM_VERSION"))
  normalizePath(root, winslash = "/", mustWork = TRUE)
}

fake_config <- function(port = free_port(), ...) {
  base <- list(
    host = "127.0.0.1",
    port = as.integer(port),
    rscriptPath = rscript_bin(),
    maxUploadSizeMB = 500L,
    browser = "none",
    startupTimeoutSec = 10
  )
  extra <- list(...)
  for (nm in names(extra)) base[[nm]] <- extra[[nm]]
  base
}

with_fake_environment <- function(code, data_dir = temp_data_dir(), root = make_fake_root(),
                                  env = list()) {
  vars <- c(
    list(
      JBIBLIOMETRIX_DATA_DIR = data_dir,
      JBIBLIOMETRIX_RESOURCE_ROOT = root
    ),
    env
  )
  with_env(vars, code)
}

write_fake_rscript <- function(dir, lines) {
  path <- file.path(dir, "fake-Rscript")
  writeLines(c("#!/bin/sh", lines), path)
  Sys.chmod(path, "0755")
  path
}

probe_output_lines <- function(package_names, missing = character(),
                               versions = list(), custom_bm = "1",
                               bm_version = "5.4.1.9001") {
  lines <- c("JBIB_R_VERSION\tR version 4.6.0 (2026-04-24)")
  for (pkg in package_names) {
    installed <- !pkg %in% missing
    ver <- if (installed) {
      if (!is.null(versions[[pkg]])) versions[[pkg]] else if (identical(pkg, "bibliometrix")) bm_version else "9.9.9"
    } else ""
    custom <- if (identical(pkg, "bibliometrix")) {
      if (!installed) "NA" else custom_bm
    } else "NA"
    lines <- c(lines, paste("JBIB_PKG", pkg, as.integer(installed), ver, custom, sep = "\t"))
  }
  lines
}

analysis_env <- function(data_dir, root) {
  list(JBIBLIOMETRIX_DATA_DIR = data_dir, JBIBLIOMETRIX_RESOURCE_ROOT = root)
}
