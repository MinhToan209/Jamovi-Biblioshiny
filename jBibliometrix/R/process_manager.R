# Independent Shiny process management for jBibliometrix.

null_device <- function() {
  if (identical(Sys.info()[["sysname"]], "Windows")) "nul" else "/dev/null"
}

# -- Process inspection -------------------------------------------------------

process_is_alive <- function(pid) {
  pid <- suppressWarnings(as.integer(pid))
  if (length(pid) != 1L || is.na(pid) || pid <= 0L) return(FALSE)
  if (requireNamespace("ps", quietly = TRUE)) {
    return(tryCatch({
      handle <- ps::ps_handle(pid)
      isTRUE(ps::ps_is_running(handle))
    }, error = function(e) FALSE, warning = function(w) FALSE))
  }
  tryCatch({
    tools::pskill(pid, signal = 0L)
    TRUE
  }, error = function(e) FALSE, warning = function(w) FALSE)
}

process_cmdline <- function(pid) {
  pid <- suppressWarnings(as.integer(pid))
  if (length(pid) != 1L || is.na(pid) || pid <= 0L) return(character())
  if (requireNamespace("ps", quietly = TRUE)) {
    out <- tryCatch(
      as.character(ps::ps_cmdline(ps::ps_handle(pid))),
      error = function(e) character(),
      warning = function(w) character()
    )
    if (length(out)) return(out)
  }
  if (!identical(Sys.info()[["sysname"]], "Windows")) {
    out <- tryCatch(
      system2("ps", c("-p", as.character(pid), "-o", "command="),
              stdout = TRUE, stderr = FALSE),
      error = function(e) character(),
      warning = function(w) character()
    )
    out <- trimws(out)
    out <- out[nzchar(out)]
    if (length(out)) return(out)
  }
  character()
}

state_identity_ok <- function(state) {
  if (is.null(state) || !is.list(state)) return(FALSE)
  pid <- suppressWarnings(as.integer(state$pid %||% NA_integer_))
  if (length(pid) != 1L || is.na(pid) || pid <= 0L) return(FALSE)
  token <- trim_scalar(state$instanceToken %||% "")
  if (nchar(token) < 8L) return(FALSE)
  if (!process_is_alive(pid)) return(FALSE)
  cmdline <- process_cmdline(pid)
  if (!length(cmdline)) return(FALSE)
  any(grepl(token, cmdline, fixed = TRUE))
}

inspect_managed_state <- function(path = state_file()) {
  rs <- read_state(path)
  if (!isTRUE(rs$present)) {
    return(list(status = "none", state = NULL, alive = FALSE, identity_ok = FALSE,
                stale = FALSE, reason = NULL, error = NULL))
  }
  if (!isTRUE(rs$ok)) {
    return(list(status = "stale", state = NULL, alive = FALSE, identity_ok = FALSE,
                stale = TRUE, reason = "corrupt_state", error = rs$error))
  }
  state <- rs$state
  pid <- suppressWarnings(as.integer(state$pid %||% NA_integer_))
  if (length(pid) != 1L || is.na(pid) || pid <= 0L) {
    return(list(status = "stale", state = state, alive = FALSE, identity_ok = FALSE,
                stale = TRUE, reason = "invalid_pid",
                error = "Saved session metadata has no valid PID."))
  }
  alive <- process_is_alive(pid)
  if (!alive) {
    return(list(status = "stale", state = state, alive = FALSE, identity_ok = FALSE,
                stale = TRUE, reason = "process_exited",
                error = paste0("Saved process PID ", pid, " is no longer running.")))
  }
  if (!state_identity_ok(state)) {
    return(list(status = "stale", state = state, alive = TRUE, identity_ok = FALSE,
                stale = TRUE, reason = "pid_identity_mismatch",
                error = paste0(
                  "PID ", pid, " is alive but does not match the saved jBibliometrix ",
                  "instance token; it will not be stopped or treated as ours."
                )))
  }
  url <- trim_scalar(state$browserUrl %||% "")
  if (!nzchar(url)) {
    host <- trim_scalar(state$host %||% "127.0.0.1")
    port <- suppressWarnings(as.integer(state$port %||% 3838L))
    url <- sprintf("http://%s:%d", browser_host(host), port)
  }
  state$browserUrl <- url
  list(status = "running", state = state, alive = TRUE, identity_ok = TRUE,
       stale = FALSE, reason = NULL, error = NULL)
}

cleanup_stale_state <- function(inspection, path = state_file()) {
  if (!isTRUE(inspection$stale)) return(FALSE)
  remove_state(path)
}

remove_state_if_token <- function(token, path = state_file()) {
  rs <- read_state(path)
  if (!isTRUE(rs$present)) return(TRUE)
  if (isTRUE(rs$ok) && identical(trim_scalar(rs$state$instanceToken %||% ""), token)) {
    return(remove_state(path))
  }
  FALSE
}

# -- Logs ---------------------------------------------------------------------

read_file_tail <- function(path, max_lines = 80, max_bytes = 32768) {
  if (is.null(path) || !nzchar(path) || !file.exists(path) || dir.exists(path)) return("")
  size <- file.info(path)$size
  if (is.na(size) || size <= 0) return("")
  raw <- tryCatch({
    con <- file(path, open = "rb")
    on.exit(close(con), add = TRUE)
    truncated <- size > max_bytes
    if (truncated) seek(con, where = size - max_bytes, origin = "start")
    readBin(con, what = "raw", n = min(size, max_bytes))
  }, error = function(e) raw(0))
  txt <- raw_to_text(raw)
  if (!nzchar(txt)) return("")
  lines <- strsplit(txt, "\r?\n", perl = TRUE)[[1]]
  if (length(lines) > max_lines) lines <- tail(lines, max_lines)
  paste(lines, collapse = "\n")
}

read_log_tail <- function(state, max_lines = 80, max_bytes = 32768) {
  if (is.null(state)) return("No startup logs are available.")
  out_path <- trim_scalar(state$logStdout %||% "")
  err_path <- trim_scalar(state$logStderr %||% "")
  out_tail <- read_file_tail(out_path, max_lines = max_lines, max_bytes = max_bytes)
  err_tail <- read_file_tail(err_path, max_lines = max_lines, max_bytes = max_bytes)
  parts <- character()
  if (nzchar(out_tail)) parts <- c(parts, "--- stdout (latest output) ---", out_tail)
  if (nzchar(err_tail)) parts <- c(parts, "--- stderr (latest output) ---", err_tail)
  if (!length(parts)) {
    return(paste0(
      "No log output has been written yet.\n",
      if (nzchar(out_path)) paste0("stdout: ", out_path) else "",
      if (nzchar(err_path)) paste0("\nstderr: ", err_path) else ""
    ))
  }
  paste(parts, collapse = "\n")
}

new_log_paths <- function(token, dir = logs_dir(create = TRUE)) {
  if (!dir.exists(dir)) dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  stamp <- format(Sys.time(), "%Y%m%d_%H%M%S")
  prefix <- file.path(dir, paste0("biblioshiny_", stamp, "_", substr(token, 1, 8)))
  list(stdout = paste0(prefix, ".out.log"), stderr = paste0(prefix, ".err.log"))
}

# -- Browser launch -----------------------------------------------------------

open_browser_url <- function(url, platform = Sys.info()[["sysname"]]) {
  url <- trim_scalar(url)
  if (!grepl("^https?://[A-Za-z0-9.-]+(:[0-9]{1,5})?/?$", url)) {
    return(list(ok = FALSE, error = paste0("Refusing to open invalid URL: ", url)))
  }
  result <- tryCatch({
    if (identical(platform, "Darwin")) {
      if (!file.exists("/usr/bin/open")) {
        list(ok = FALSE, error = "/usr/bin/open is not available.")
      } else {
        system2("/usr/bin/open", args = url, wait = FALSE, stdout = FALSE, stderr = FALSE)
        list(ok = TRUE, error = NULL)
      }
    } else if (identical(platform, "Windows")) {
      utils::browseURL(url)
      list(ok = TRUE, error = NULL)
    } else {
      xdg <- Sys.which("xdg-open")
      if (nzchar(xdg)) {
        system2(xdg, args = url, wait = FALSE, stdout = FALSE, stderr = FALSE)
        list(ok = TRUE, error = NULL)
      } else {
        utils::browseURL(url)
        list(ok = TRUE, error = NULL)
      }
    }
  }, error = function(e) list(ok = FALSE, error = conditionMessage(e)),
     warning = function(w) list(ok = FALSE, error = conditionMessage(w)))
  result
}

# -- Launch -------------------------------------------------------------------

launch_error_result <- function(error, ...) {
  c(list(ok = FALSE, error = error), list(...))
}

launch_biblioshiny <- function(config, run_preflight = TRUE, open_browser = TRUE,
                               opener = open_browser_url, poll_interval = 0.25,
                               timeout_override = NULL) {
  config <- tryCatch(validate_config(config), error = function(e) e)
  if (inherits(config, "error")) {
    return(launch_error_result(conditionMessage(config), failureType = "configuration"))
  }
  timeout <- if (is.null(timeout_override)) config$startupTimeoutSec else as.numeric(timeout_override)

  with_operation_lock({
    messages <- character()
    warnings <- character()
    inspection <- inspect_managed_state()
    if (isTRUE(inspection$stale)) {
      cleanup_stale_state(inspection)
      messages <- c(messages, paste0(
        "Removed stale session metadata (", inspection$reason,
        if (!is.null(inspection$state) && !is.null(inspection$state$pid)) {
          paste0(", PID ", inspection$state$pid)
        } else "",
        "). No unrelated process was terminated."
      ))
      inspection <- inspect_managed_state()
    }

    if (identical(inspection$status, "running")) {
      state <- inspection$state
      url <- state$browserUrl
      ready <- wait_for_ready(
        url,
        timeout = min(5, max(1, config$startupTimeoutSec)),
        poll_interval = poll_interval,
        process_alive = function() state_identity_ok(state)
      )
      if (isTRUE(ready$ready)) {
        browser <- list(ok = TRUE, error = NULL)
        if (isTRUE(open_browser) && identical(config$browser, "system")) {
          browser <- tryCatch(opener(url), error = function(e) list(ok = FALSE, error = conditionMessage(e)))
          if (is.list(browser) && identical(browser$ok, FALSE)) {
            warnings <- c(warnings, paste0("Browser could not be opened: ", browser$error %||% "unknown error"))
          }
        }
        messages <- c(messages, paste0(
          "A managed Biblioshiny process is already running (PID ", state$pid,
          ") at ", url, ". No duplicate process was started."
        ))
        return(list(
          ok = TRUE, duplicate = TRUE, ready = TRUE, state = state,
           url = url, pid = state$pid,
          messages = messages, warnings = warnings, browser = browser,
          sourceVersion = source_version_label()
        ))
      }
      return(launch_error_result(
        error = paste0(
          "A managed Biblioshiny process is already running (PID ", state$pid,
          ") but did not answer at ", url, " within ",
          round(min(5, max(1, config$startupTimeoutSec))), " seconds. ",
          "Use 'Stop Biblioshiny' before starting a new session."
        ),
        failureType = "duplicate_unresponsive", duplicate = TRUE, state = state,
        messages = messages, warnings = warnings,
        sourceVersion = source_version_label()
      ))
    }

    if (port_is_in_use(config$host, config$port)) {
      return(launch_error_result(
        error = paste0(
          "Port ", config$port, " on ", config$host,
          " is already in use by another process. jBibliometrix will not reuse ",
          "or terminate unmanaged processes. Choose another port or stop the ",
          "process using that port."
        ),
        failureType = "port_in_use", messages = messages,
        warnings = warnings, sourceVersion = source_version_label()
      ))
    }

    rscript <- tryCatch(detect_rscript(config$rscriptPath), error = function(e) e)
    if (inherits(rscript, "error")) {
      return(launch_error_result(
        conditionMessage(rscript), failureType = "rscript_detection",
        messages = messages, warnings = warnings,
        sourceVersion = source_version_label()
      ))
    }

    dep_result <- NULL
    if (isTRUE(run_preflight)) {
      dep_result <- check_dependencies(rscript$path, lib = library_dir())
      if (!isTRUE(dep_result$ok)) {
        setup_cmd <- dependency_setup_command(rscript$path, library_dir())
        messages <- c(messages,
                      "Dependencies are missing or outdated for the selected Rscript; running automatic dependency setup into the dedicated library.")
        setup_result <- run_dependency_setup(
          rscript$path, library_dir(create = TRUE),
          force = !is.null(dep_result$custom_problem)
        )
        if (isTRUE(setup_result$ok)) {
          messages <- c(messages,
                        "Automatic dependency setup completed; re-running dependency preflight.")
          dep_result <- check_dependencies(rscript$path, lib = library_dir())
        }
        if (!isTRUE(dep_result$ok)) {
          setup_note <- if (!isTRUE(setup_result$ok)) {
            paste0(" Automatic dependency setup failed: ",
                   setup_result$error %||% "unknown error",
                   if (nzchar(setup_result$output %||% "")) {
                     paste0(" Setup output: ", setup_result$output)
                   } else "")
          } else {
            " Automatic dependency setup completed but dependencies are still incompatible."
          }
          return(launch_error_result(
            paste0("Dependency preflight failed for ", rscript$path, ". ",
                   dep_result$error, setup_note),
            failureType = "missing_dependencies", dependencyCheck = dep_result,
            setupAttempt = setup_result,
            setupCommand = setup_cmd, rscript = rscript,
            messages = c(messages, "Dependency preflight did not pass; the Shiny process was not started."),
            warnings = warnings, sourceVersion = source_version_label()
          ))
        }
      }
    }

    launcher <- tryCatch(script_path("launch_biblioshiny.R"), error = function(e) e)
    if (inherits(launcher, "error")) {
      return(launch_error_result(
        conditionMessage(launcher), failureType = "missing_launcher",
        messages = messages, warnings = warnings,
        sourceVersion = source_version_label()
      ))
    }

    token <- new_instance_token()
    log_paths <- new_log_paths(token)
    lib <- path.expand(library_dir(create = TRUE))
    url <- server_url(config)
    args <- c(
      "--vanilla",
      launcher,
      paste0("--host=", config$host),
      paste0("--port=", config$port),
      paste0("--library=", lib),
      paste0("--max-upload-mb=", config$maxUploadSizeMB),
      paste0("--instance-token=", token)
    )

    proc <- tryCatch(
      processx::process$new(
        command = rscript$path,
        args = args,
        stdin = null_device(),
        stdout = log_paths$stdout,
        stderr = log_paths$stderr,
        env = standalone_child_env(c(R_LIBS = lib)),
        cleanup = FALSE,
        wd = data_dir(create = TRUE)
      ),
      error = function(e) e
    )
    if (inherits(proc, "error")) {
      return(launch_error_result(
        paste0("Failed to start Rscript: ", conditionMessage(proc)),
        failureType = "spawn_failed", rscript = rscript,
        messages = messages, warnings = warnings, sourceVersion = source_version_label(),
        logStdout = log_paths$stdout, logStderr = log_paths$stderr
      ))
    }

    pid <- proc$get_pid()
    state <- list(
      pid = as.integer(pid),
      instanceToken = token,
      host = config$host,
      port = as.integer(config$port),
      browserUrl = url,
      rscriptPath = rscript$path,
      rscriptVersion = rscript$version,
      rscriptSource = rscript$source,
      launcherScript = launcher,
      library = lib,
      maxUploadSizeMB = config$maxUploadSizeMB,
      sourceVersion = source_version(),
      sourceUpstreamCommit = source_upstream_info()$commit,
      startedAt = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
      ready = FALSE,
      readyAt = NULL,
      logStdout = log_paths$stdout,
      logStderr = log_paths$stderr
    )
    state_ok <- tryCatch({
      write_state(state)
      TRUE
    }, error = function(e) e)
    if (inherits(state_ok, "error")) {
      tryCatch(ps::ps_kill(ps::ps_handle(pid), grace = 2000), error = function(e) NULL)
      return(launch_error_result(
        conditionMessage(state_ok), failureType = "state_write_failed",
        rscript = rscript, messages = messages, warnings = warnings,
        sourceVersion = source_version_label()
      ))
    }

    messages <- c(messages, paste0("Started standalone Rscript process PID ", pid, "."))
    wait <- wait_for_ready(
      url,
      timeout = timeout,
      poll_interval = poll_interval,
      process_alive = function() isTRUE(tryCatch(proc$is_alive(), error = function(e) FALSE))
    )

    if (!isTRUE(wait$ready)) {
      log_tail <- read_log_tail(state)
      alive <- process_is_alive(pid)
      identity_ok <- state_identity_ok(state)
      if (alive && identity_ok) {
        tryCatch(ps::ps_kill(ps::ps_handle(pid), grace = 2500), error = function(e) NULL)
      }
      remove_state_if_token(token)
      failure_type <- if (identical(wait$reason, "timeout")) "startup_timeout" else "startup_failed"
      reason_text <- if (identical(wait$reason, "timeout")) {
        paste0("Biblioshiny did not become ready at ", url, " within ", timeout, " seconds.")
      } else {
        paste0("The Biblioshiny process exited before becoming ready at ", url, ".")
      }
      return(launch_error_result(
        error = paste0(reason_text, " See startup messages and logs for details."),
        failureType = failure_type, state = state, rscript = rscript,
        messages = messages, warnings = warnings,
        sourceVersion = source_version_label(), logTail = log_tail,
        logStdout = log_paths$stdout, logStderr = log_paths$stderr,
        elapsed = wait$elapsed
      ))
    }

    state$ready <- TRUE
    state$readyAt <- format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z")
    tryCatch(write_state(state), error = function(e) NULL)

    browser <- list(ok = TRUE, error = NULL)
    if (isTRUE(open_browser) && identical(config$browser, "system")) {
      browser <- tryCatch(opener(url), error = function(e) list(ok = FALSE, error = conditionMessage(e)))
      if (is.list(browser) && identical(browser$ok, FALSE)) {
        warnings <- c(warnings, paste0("Browser could not be opened: ", browser$error %||% "unknown error"))
      } else {
        messages <- c(messages, paste0("Opened in the system default browser: ", url))
      }
    } else if (identical(config$browser, "none")) {
      messages <- c(messages, "Automatic browser launch is disabled; open the Server URL manually.")
    }
    messages <- c(messages, paste0("Server is ready at ", url, "."))
    log_tail <- read_log_tail(state, max_lines = 40)
    list(
      ok = TRUE, duplicate = FALSE, ready = TRUE, state = state,
      url = url, pid = state$pid, rscript = rscript,
      messages = messages, warnings = warnings, browser = browser,
      sourceVersion = source_version_label(), logTail = log_tail,
      logStdout = log_paths$stdout, logStderr = log_paths$stderr
    )
  })
}

# -- Stop ---------------------------------------------------------------------

stop_biblioshiny <- function(timeout = 5, state_path = state_file()) {
  with_operation_lock({
    inspection <- inspect_managed_state(state_path)
    if (identical(inspection$status, "none")) {
      return(list(ok = TRUE, stopped = FALSE, message = "No managed Biblioshiny process is running."))
    }
    if (isTRUE(inspection$stale)) {
      cleanup_stale_state(inspection, state_path)
      return(list(
        ok = TRUE, stopped = FALSE, staleCleaned = TRUE,
        message = paste0(
          "Removed stale metadata (", inspection$reason, "). ",
          "No unrelated process was killed."
        ),
        state = inspection$state
      ))
    }
    state <- inspection$state
    pid <- as.integer(state$pid)
    if (!state_identity_ok(state)) {
      remove_state_if_token(state$instanceToken %||% "", state_path)
      return(list(
        ok = FALSE, stopped = FALSE,
        error = paste0("Refusing to stop PID ", pid, ": process identity could not be verified."),
        state = state
      ))
    }
    kill_result <- tryCatch({
      handle <- ps::ps_handle(pid)
      ps::ps_kill(handle, grace = as.integer(max(100, timeout * 1000)))
      TRUE
    }, error = function(e) e)
    if (inherits(kill_result, "error")) {
      return(list(
        ok = FALSE, stopped = FALSE,
        error = paste0("Could not stop PID ", pid, ": ", conditionMessage(kill_result)),
        state = state
      ))
    }
    deadline <- proc.time()[["elapsed"]] + timeout + 1
    repeat {
      alive <- process_is_alive(pid) && state_identity_ok(state)
      if (!alive) break
      if (proc.time()[["elapsed"]] >= deadline) break
      Sys.sleep(0.1)
    }
    still_alive <- process_is_alive(pid) && state_identity_ok(state)
    if (still_alive) {
      return(list(
        ok = FALSE, stopped = FALSE,
        error = paste0("Timed out waiting for PID ", pid, " to stop."),
        state = state
      ))
    }
    remove_state_if_token(state$instanceToken %||% "", state_path)
    list(
      ok = TRUE, stopped = TRUE, staleCleaned = FALSE,
      message = paste0("Stopped managed Biblioshiny process PID ", pid, "."),
      state = state, pid = pid,
      logTail = read_log_tail(state, max_lines = 30)
    )
  })
}

# -- Status / existing session ------------------------------------------------

get_status <- function(config = NULL, cleanup_stale = TRUE) {
  messages <- character()
  warnings <- character()
  inspection <- inspect_managed_state()
  stale_info <- NULL
  stale_cleaned <- FALSE
  if (isTRUE(inspection$stale)) {
    stale_info <- inspection
    if (isTRUE(cleanup_stale)) {
      cleanup_stale_state(inspection)
      stale_cleaned <- TRUE
      messages <- c(messages, paste0(
        "Removed stale session metadata (", inspection$reason,
        if (!is.null(inspection$state) && !is.null(inspection$state$pid)) {
          paste0(", PID ", inspection$state$pid)
        } else "",
        "). No unrelated process was killed."
      ))
    }
    active_inspection <- list(status = "none", state = NULL, alive = FALSE,
                              identity_ok = FALSE, stale = FALSE, reason = NULL, error = NULL)
  } else {
    active_inspection <- inspection
  }

  running <- identical(active_inspection$status, "running")
  state <- if (running) active_inspection$state else NULL
  ready <- NULL
  if (running) {
    # A cold Biblioshiny page can take longer than a normal health check while
    # the single-threaded Shiny process is rendering its UI.
    ready <- http_ready(state$browserUrl, timeout = 5)
    if (!isTRUE(ready$ok)) {
      warnings <- c(warnings, paste0(
        "Managed process PID ", state$pid, " is alive but not responding at ",
        state$browserUrl, "."
      ))
    }
  } else if (!is.null(config)) {
    cfg_check <- tryCatch(validate_config(config), error = function(e) NULL)
    if (!is.null(cfg_check) && port_is_in_use(cfg_check$host, cfg_check$port)) {
      warnings <- c(warnings, paste0(
        "Port ", cfg_check$port, " on ", cfg_check$host,
        " is occupied by a process not managed by jBibliometrix."
      ))
    }
  }

  rscript_info <- NULL
  if (!running && !is.null(config)) {
    rscript_explicit <- trim_scalar(config$rscriptPath %||% "")
    rscript_info <- tryCatch(detect_rscript(rscript_explicit), error = function(e) e)
  }

  list(
    ok = TRUE, running = running, ready = isTRUE(ready$ok), ready_detail = ready,
    stale_cleaned = stale_cleaned, stale_info = stale_info, inspection = active_inspection,
    state = state, rscript = rscript_info,
    sourceVersion = source_version_label(), sourceVersionValue = source_version(),
    sourceUpstream = source_upstream_info(),
    messages = messages, warnings = warnings
  )
}

open_existing_session <- function(config = NULL, opener = open_browser_url,
                                  readiness_timeout = 5) {
  with_operation_lock({
    inspection <- inspect_managed_state()
    if (isTRUE(inspection$stale)) {
      cleanup_stale_state(inspection)
      return(list(
        ok = FALSE, opened = FALSE, staleCleaned = TRUE,
        error = paste0(
          "No active managed Biblioshiny session exists. Stale metadata was removed (",
          inspection$reason, "). Use 'Open Biblioshiny' to start a session."
        )
      ))
    }
    if (!identical(inspection$status, "running")) {
      return(list(
        ok = FALSE, opened = FALSE,
        error = "No active managed Biblioshiny session exists. Use 'Open Biblioshiny' to start a session."
      ))
    }
    state <- inspection$state
    url <- state$browserUrl
    wait <- wait_for_ready(
      url, timeout = readiness_timeout, poll_interval = 0.25,
      process_alive = function() state_identity_ok(state)
    )
    if (!isTRUE(wait$ready)) {
      return(list(
        ok = FALSE, opened = FALSE, state = state,
        error = paste0(
          "Managed session PID ", state$pid, " is running but did not answer at ",
          url, " within ", readiness_timeout, " seconds (", wait$reason, ")."
        )
      ))
    }
    browser <- tryCatch(opener(url), error = function(e) list(ok = FALSE, error = conditionMessage(e)))
    if (is.list(browser) && identical(browser$ok, FALSE)) {
      return(list(
        ok = FALSE, opened = FALSE, state = state,
        error = paste0("Could not open the browser: ", browser$error %||% "unknown error")
      ))
    }
    list(
      ok = TRUE, opened = TRUE, state = state, url = url, pid = state$pid,
      message = paste0("Opened existing managed Biblioshiny session at ", url,
                       " (PID ", state$pid, ").")
    )
  })
}
