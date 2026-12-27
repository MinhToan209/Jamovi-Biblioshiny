# Runtime configuration, paths, validation, and persistent state helpers.
# All functions here are internal to the jBibliometrix jamovi module.

JBIBLIOMETRIX_NAME <- "jBibliometrix"

`%||%` <- function(x, y) {
  if (is.null(x) || length(x) == 0) y else x
}

trim_scalar <- function(x) {
  if (is.null(x) || length(x) == 0) return("")
  x <- as.character(x)[1]
  if (is.na(x)) return("")
  trimws(x)
}

# -- Paths --------------------------------------------------------------------

data_dir <- function(create = TRUE) {
  override <- Sys.getenv("JBIBLIOMETRIX_DATA_DIR", "")
  path <- if (nzchar(override)) {
    path.expand(override)
  } else {
    tools::R_user_dir(JBIBLIOMETRIX_NAME, "data")
  }
  if (create && !dir.exists(path)) {
    dir.create(path, recursive = TRUE, showWarnings = FALSE)
  }
  if (create && !dir.exists(path)) {
    stop(
      "Could not create the jBibliometrix data directory: ", path,
      ". Check that your user account can write to this location or set ",
      "JBIBLIOMETRIX_DATA_DIR to a writable directory.",
      call. = FALSE
    )
  }
  path
}

logs_dir <- function(create = TRUE) {
  path <- file.path(data_dir(create = create), "logs")
  if (create && !dir.exists(path)) {
    dir.create(path, recursive = TRUE, showWarnings = FALSE)
  }
  path
}

library_dir <- function(create = FALSE) {
  path <- file.path(data_dir(create = create), "R-library")
  if (create && !dir.exists(path)) {
    dir.create(path, recursive = TRUE, showWarnings = FALSE)
  }
  path
}

state_file <- function() {
  file.path(data_dir(create = FALSE), "biblioshiny_state.json")
}

lock_dir <- function() {
  file.path(data_dir(create = FALSE), "biblioshiny_operation.lock")
}

module_root <- function() {
  env <- Sys.getenv("JBIBLIOMETRIX_RESOURCE_ROOT", "")
  if (nzchar(env) && dir.exists(env)) {
    return(normalizePath(env, winslash = "/", mustWork = FALSE))
  }
  root <- tryCatch(system.file(package = JBIBLIOMETRIX_NAME), error = function(e) "")
  if (nzchar(root) && dir.exists(root)) {
    return(normalizePath(root, winslash = "/", mustWork = FALSE))
  }
  stop(
    "Cannot locate the jBibliometrix module resources. Reinstall the module ",
    "or set JBIBLIOMETRIX_RESOURCE_ROOT to the module directory.",
    call. = FALSE
  )
}

# Resources can be reached as <root>/<path> (installed R package) or
# <root>/inst/<path> (source checkout / pkgload).
resource_path <- function(...) {
  rel <- do.call(file.path, as.list(c(...)))
  roots <- character()
  env <- Sys.getenv("JBIBLIOMETRIX_RESOURCE_ROOT", "")
  if (nzchar(env)) roots <- c(roots, env)
  root <- tryCatch(system.file(package = JBIBLIOMETRIX_NAME), error = function(e) "")
  if (nzchar(root)) roots <- c(roots, root)
  roots <- unique(roots[dir.exists(roots)])
  for (r in roots) {
    for (candidate in c(file.path(r, rel), file.path(r, "inst", rel))) {
      if (file.exists(candidate) || dir.exists(candidate)) {
        return(normalizePath(candidate, winslash = "/", mustWork = FALSE))
      }
    }
  }
  stop(
    "Required jBibliometrix resource was not found: ", rel,
    ". Reinstall the module or set JBIBLIOMETRIX_RESOURCE_ROOT.",
    call. = FALSE
  )
}

script_path <- function(name) {
  path <- resource_path("scripts", name)
  if (!file.exists(path)) {
    stop("Required jBibliometrix script is missing: ", path, call. = FALSE)
  }
  path
}

source_package_dir <- function() {
  resource_path("biblioshiny_ollama")
}

upstream_version_file <- function() {
  candidates <- character()
  env <- Sys.getenv("JBIBLIOMETRIX_RESOURCE_ROOT", "")
  if (nzchar(env)) candidates <- c(candidates, file.path(env, "UPSTREAM_VERSION"), file.path(env, "inst", "UPSTREAM_VERSION"))
  root <- tryCatch(system.file(package = JBIBLIOMETRIX_NAME), error = function(e) "")
  if (nzchar(root)) candidates <- c(candidates, file.path(root, "UPSTREAM_VERSION"), file.path(root, "inst", "UPSTREAM_VERSION"))
  candidates <- candidates[file.exists(candidates)]
  if (length(candidates)) return(candidates[1])
  ""
}

source_version <- function() {
  desc_path <- file.path(source_package_dir(), "DESCRIPTION")
  if (!file.exists(desc_path)) return("unknown")
  desc <- tryCatch(read.dcf(desc_path), error = function(e) NULL)
  if (is.null(desc) || !"Version" %in% colnames(desc)) return("unknown")
  trim_scalar(desc[1, "Version"])
}

source_upstream_info <- function() {
  path <- upstream_version_file()
  out <- list(repository = "https://github.com/MinhToan209/biblioshiny_ollama",
              commit = "unknown")
  if (!nzchar(path) || !file.exists(path)) return(out)
  lines <- tryCatch(readLines(path, warn = FALSE), error = function(e) character())
  for (line in lines) {
    if (grepl("^Repository:", line)) out$repository <- trim_scalar(sub("^Repository:", "", line))
    if (grepl("^Commit:", line)) out$commit <- trim_scalar(sub("^Commit:", "", line))
  }
  out
}

source_version_label <- function() {
  version <- source_version()
  upstream <- source_upstream_info()
  commit <- upstream$commit
  if (nzchar(commit) && !identical(commit, "unknown")) {
    paste0(version, " (upstream ", substr(commit, 1, 7), ")")
  } else {
    version
  }
}

# -- Validation ---------------------------------------------------------------

as_whole_number <- function(x) {
  if (is.null(x) || length(x) == 0) return(NA_real_)
  if (is.character(x)) {
    x <- trimws(x[1])
    if (!grepl("^[0-9]+$", x)) return(NA_real_)
    return(as.numeric(x))
  }
  if (!is.numeric(x) || length(x) != 1 || is.na(x) || !is.finite(x)) return(NA_real_)
  if (x != floor(x)) return(NA_real_)
  x
}

validate_host <- function(host) {
  host <- trim_scalar(host)
  if (!nzchar(host)) {
    return(list(ok = FALSE, value = "", error = "Host must not be empty."))
  }
  if (nchar(host) > 253) {
    return(list(ok = FALSE, value = host, error = "Host is longer than 253 characters."))
  }
  if (!grepl("^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$", host)) {
    return(list(ok = FALSE, value = host,
                error = paste0("Invalid host '", host,
                               "'. Use a local hostname or IPv4 address such as 127.0.0.1.")))
  }
  if (grepl("^[0-9.]+$", host)) {
    parts <- strsplit(host, ".", fixed = TRUE)[[1]]
    if (length(parts) != 4L || any(!nzchar(parts)) || any(nchar(parts) > 3L) ||
        any(as.integer(parts) > 255L) || any(nchar(parts) > 1L & startsWith(parts, "0"))) {
      return(list(ok = FALSE, value = host,
                  error = paste0("Invalid IPv4 address '", host, "'.")))
    }
  }
  list(ok = TRUE, value = host, error = NULL)
}

validate_port <- function(port) {
  n <- as_whole_number(port)
  if (is.na(n) || n < 1 || n > 65535) {
    return(list(ok = FALSE, value = NA_integer_,
                error = "Port must be a whole number between 1 and 65535."))
  }
  list(ok = TRUE, value = as.integer(n), error = NULL)
}

normalize_url <- function(url) {
  url <- trim_scalar(url)
  sub("/+$", "", url)
}

validate_upload_mb <- function(mb) {
  n <- as_whole_number(mb)
  if (is.na(n) || n < 1 || n > 102400) {
    return(list(ok = FALSE, value = NA_integer_,
                error = "Maximum upload size must be a whole number of megabytes between 1 and 102400."))
  }
  list(ok = TRUE, value = as.integer(n), error = NULL)
}

validate_timeout <- function(sec) {
  if (is.character(sec)) sec <- suppressWarnings(as.numeric(trimws(sec[1])))
  if (!is.numeric(sec) || length(sec) != 1 || is.na(sec) || !is.finite(sec) ||
      sec < 0.1 || sec > 3600) {
    return(list(ok = FALSE, value = NA_real_,
                error = "Startup timeout must be a number of seconds between 0.1 and 3600."))
  }
  list(ok = TRUE, value = as.numeric(sec), error = NULL)
}

validate_browser <- function(browser) {
  browser <- trim_scalar(browser)
  if (!nzchar(browser)) browser <- "system"
  if (!browser %in% c("system", "none")) {
    return(list(ok = FALSE, value = "system",
                error = "Browser must be 'system' (system default browser) or 'none'."))
  }
  list(ok = TRUE, value = browser, error = NULL)
}

validate_config <- function(config) {
  if (!is.list(config)) config <- list()
  errors <- character()
  host <- validate_host(config$host %||% "127.0.0.1")
  if (!host$ok) errors <- c(errors, host$error)
  port <- validate_port(config$port %||% 3838)
  if (!port$ok) errors <- c(errors, port$error)
  upload <- validate_upload_mb(config$maxUploadSizeMB %||% 500)
  if (!upload$ok) errors <- c(errors, upload$error)
  timeout <- validate_timeout(config$startupTimeoutSec %||% 180)
  if (!timeout$ok) errors <- c(errors, timeout$error)
  browser <- validate_browser(config$browser %||% "system")
  if (!browser$ok) errors <- c(errors, browser$error)
  rscript <- trim_scalar(config$rscriptPath %||% "")
  if (nzchar(rscript)) rscript <- path.expand(rscript)
  if (grepl("[[:cntrl:]]", rscript)) {
    errors <- c(errors, "Rscript path must not contain control characters.")
  }
  if (length(errors)) {
    stop(paste(unique(errors), collapse = " "), call. = FALSE)
  }
  list(
    host = host$value,
    port = port$value,
    rscriptPath = rscript,
    maxUploadSizeMB = upload$value,
    browser = browser$value,
    startupTimeoutSec = timeout$value
  )
}

option_value <- function(opts, name, default = NULL) {
  if (is.null(opts)) return(default)
  if (is.list(opts) && !inherits(opts, "R6")) {
    return(opts[[name]] %||% default)
  }
  # jmvcore Options objects expose get(name); fall back to [[name]].
  val <- tryCatch(opts$get(name), error = function(e) NULL)
  if (is.null(val)) val <- tryCatch(opts[[name]], error = function(e) NULL)
  if (is.null(val)) default else val
}

config_from_options <- function(opts) {
  validate_config(list(
    host = option_value(opts, "host", "127.0.0.1"),
    port = option_value(opts, "port", 3838),
    rscriptPath = option_value(opts, "rscriptPath", ""),
    maxUploadSizeMB = option_value(opts, "maxUploadSizeMB", 500),
    browser = option_value(opts, "browser", "system"),
    startupTimeoutSec = option_value(opts, "startupTimeoutSec", 180)
  ))
}

browser_host <- function(host) {
  host <- trim_scalar(host)
  if (host %in% c("0.0.0.0", "::", "[::]")) return("127.0.0.1")
  host
}

server_url <- function(config) {
  sprintf("http://%s:%d", browser_host(config$host), as.integer(config$port))
}

is_loopback_host <- function(host) {
  host <- tolower(trim_scalar(host))
  host %in% c("127.0.0.1", "localhost", "::1") || startsWith(host, "127.")
}

# -- Persistent state ---------------------------------------------------------

new_instance_token <- function() {
  pool <- c(letters, LETTERS, as.character(0:9))
  paste0(sample(pool, 40L, replace = TRUE), collapse = "")
}

read_state <- function(path = state_file()) {
  if (!file.exists(path)) {
    return(list(ok = TRUE, present = FALSE, state = NULL, error = NULL))
  }
  raw <- tryCatch(readLines(path, warn = FALSE, encoding = "UTF-8"), error = function(e) NULL)
  if (is.null(raw) || !length(raw)) {
    return(list(ok = FALSE, present = TRUE, state = NULL,
                error = paste0("State file is empty or unreadable: ", path)))
  }
  state <- tryCatch(
    jsonlite::fromJSON(paste(raw, collapse = "\n"), simplifyVector = FALSE),
    error = function(e) NULL
  )
  if (is.null(state) || !is.list(state)) {
    return(list(ok = FALSE, present = TRUE, state = NULL,
                error = paste0("State file is corrupt (invalid JSON): ", path)))
  }
  list(ok = TRUE, present = TRUE, state = state, error = NULL)
}

write_state <- function(state, path = state_file()) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  tmp <- paste0(path, ".tmp.", Sys.getpid(), ".", sample.int(999999L, 1L))
  json <- jsonlite::toJSON(state, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null")
  ok <- tryCatch({
    writeLines(json, tmp, useBytes = TRUE)
    file.rename(tmp, path)
  }, error = function(e) FALSE, warning = function(w) FALSE)
  if (!ok) {
    unlink(tmp)
    stop("Could not write jBibliometrix state file: ", path, call. = FALSE)
  }
  invisible(path)
}

remove_state <- function(path = state_file()) {
  if (file.exists(path)) {
    unlink(path, force = TRUE)
  }
  invisible(!file.exists(path))
}

# -- Operation lock -----------------------------------------------------------

acquire_lock <- function(timeout = 15, stale_after = 300) {
  path <- lock_dir()
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  deadline <- proc.time()[["elapsed"]] + timeout
  repeat {
    if (dir.create(path, showWarnings = FALSE)) {
      writeLines(as.character(Sys.getpid()), file.path(path, "owner.pid"))
      return(TRUE)
    }
    info <- file.info(path)
    if (!is.na(info$mtime) &&
        as.numeric(difftime(Sys.time(), info$mtime, units = "secs")) > stale_after) {
      unlink(path, recursive = TRUE, force = TRUE)
      next
    }
    if (proc.time()[["elapsed"]] >= deadline) return(FALSE)
    Sys.sleep(0.1)
  }
}

release_lock <- function() {
  unlink(lock_dir(), recursive = TRUE, force = TRUE)
  invisible(TRUE)
}

with_operation_lock <- function(expr, timeout = 15, stale_after = 300) {
  acquired <- acquire_lock(timeout = timeout, stale_after = stale_after)
  if (!acquired) {
    stop(
      "Another jBibliometrix launch/stop operation is still in progress. ",
      "Wait a moment and try again.",
      call. = FALSE
    )
  }
  on.exit(release_lock(), add = TRUE)
  force(expr)
}
