# jBibliometrix jamovi analysis.
# Only action buttons perform work; the Shiny application itself always runs
# in an independent Rscript process and is never embedded in jamovi.

format_bool_label <- function(x) if (isTRUE(x)) "yes" else "no"

format_server_info <- function(res = list(), config = NULL) {
  state <- res$state %||% NULL
  lines <- character()
  url <- res$url %||% (if (!is.null(state)) state$browserUrl else NULL)
  pid <- res$pid %||% (if (!is.null(state)) state$pid else NULL)
  rscript <- res$rscript
  rscript_path <- NULL
  rscript_version <- NULL
  if (is.list(rscript)) {
    rscript_path <- rscript$path
    rscript_version <- rscript$version
  }
  if (is.null(rscript_path) && !is.null(state)) rscript_path <- state$rscriptPath
  if (is.null(rscript_version) && !is.null(state)) rscript_version <- state$rscriptVersion
  if (is.null(rscript_path) && !is.null(config)) {
    detected <- tryCatch(detect_rscript(config$rscriptPath), error = function(e) NULL)
    if (!is.null(detected)) {
      rscript_path <- detected$path
      rscript_version <- detected$version
    } else if (nzchar(trim_scalar(config$rscriptPath %||% ""))) {
      rscript_path <- paste0(trim_scalar(config$rscriptPath), " (not usable)")
    }
  }
  lines <- c(lines, paste0("Server URL: ", if (!is.null(url) && nzchar(as.character(url))) url else "not running"))
  lines <- c(lines, paste0("Process ID (PID): ", if (!is.null(pid) && !is.na(pid)) as.character(pid) else "not running"))
  lines <- c(lines, paste0("R executable: ", if (!is.null(rscript_path) && nzchar(rscript_path)) rscript_path else "not detected"))
  if (!is.null(rscript_version) && nzchar(trim_scalar(rscript_version))) {
    lines <- c(lines, paste0("R version: ", trim_scalar(rscript_version)))
  }
  lines <- c(lines, paste0("Biblioshiny source version: ",
                           res$sourceVersion %||% source_version_label()))
  if (!is.null(state)) {
    if (!is.null(state$library) && nzchar(as.character(state$library))) {
      lines <- c(lines, paste0("Dedicated R library: ", state$library))
    }
    if (!is.null(state$startedAt) && nzchar(as.character(state$startedAt))) {
      lines <- c(lines, paste0("Started at: ", state$startedAt))
    }
    if (!is.null(state$readyAt) && nzchar(as.character(state$readyAt))) {
      lines <- c(lines, paste0("Ready at: ", state$readyAt))
    }
    if (!is.null(state$logStdout) && nzchar(as.character(state$logStdout))) {
      lines <- c(lines, paste0("stdout log: ", state$logStdout))
    }
    if (!is.null(state$logStderr) && nzchar(as.character(state$logStderr))) {
      lines <- c(lines, paste0("stderr log: ", state$logStderr))
    }
  }
  if (is.null(state) && !is.null(res$logStdout) && nzchar(as.character(res$logStdout))) {
    lines <- c(lines, paste0("stdout log: ", res$logStdout))
    lines <- c(lines, paste0("stderr log: ", res$logStderr %||% ""))
  }
  paste(lines, collapse = "\n")
}

format_startup_messages <- function(res) {
  out <- character()
  if (length(res$messages)) {
    out <- c(out, "Messages:", paste0("- ", res$messages))
  }
  if (length(res$warnings)) {
    if (length(out)) out <- c(out, "")
    out <- c(out, "Warnings:", paste0("- ", res$warnings))
  }
  log_tail <- res$logTail %||% ""
  if (nzchar(log_tail)) {
    if (length(out)) out <- c(out, "")
    out <- c(out, "Latest process log output:", log_tail)
  }
  if (!length(out)) "No startup messages."
  else paste(out, collapse = "\n")
}

format_error_details <- function(res) {
  out <- character()
  if (!is.null(res$error) && nzchar(as.character(res$error))) {
    out <- c(out, paste0("Error: ", res$error))
  }
  if (!is.null(res$failureType)) {
    out <- c(out, paste0("Failure type: ", res$failureType))
  }
  if (!is.null(res$dependencyCheck)) {
    if (length(out)) out <- c(out, "")
    out <- c(out, "Dependency preflight report:",
             format_dependency_report(res$dependencyCheck, res$rscript$path %||% res$dependencyCheck$rscript))
  }
  if (!is.null(res$setupCommand) && nzchar(res$setupCommand)) {
    if (length(out)) out <- c(out, "")
    out <- c(out, "Dependency setup command:", res$setupCommand)
  }
  if (!is.null(res$logTail) && nzchar(res$logTail) && !is.null(res$failureType)) {
    if (length(out)) out <- c(out, "")
    out <- c(out, "Log output at failure:", res$logTail)
  }
  if (!length(out)) "No errors."
  else paste(out, collapse = "\n")
}

format_troubleshooting <- function(res = list(), config = NULL) {
  lines <- c(
    "1. Missing or outdated dependencies are installed into jBibliometrix's dedicated user library, not jamovi's private R library.",
    paste0("   Run in a terminal: ",
           tryCatch(dependency_setup_command(
             if (is.list(res$rscript)) res$rscript$path else NULL
           ), error = function(e) "Rscript setup_dependencies.R")),
    "2. The standalone Rscript runtime must be a normal R installation with the Shiny app packages available. Use the Rscript path option to override auto-detection.",
    "3. If the port is already in use, choose another port or stop the program using it. jBibliometrix never reuses or terminates unmanaged processes.",
    "4. Configure Biblio AI, including any Ollama settings, inside the opened Biblioshiny web application's Biblio AI settings.",
    "5. Biblioshiny runs in an independent process and is not stopped when jamovi closes. Reuse it with 'Open Existing Session' or stop it with 'Stop Biblioshiny'.",
    "6. Startup and error logs are stored in the jBibliometrix data directory; see the paths in Server details and Error details."
  )
  ft <- res$failureType %||% ""
  if (identical(ft, "port_in_use")) {
    lines <- c("Hint: the configured port is occupied by another process. Change Port and click 'Open Biblioshiny' again.", "", lines)
  } else if (identical(ft, "missing_dependencies")) {
    lines <- c("Hint: dependency preflight failed. Run the dependency setup command above, then retry 'Open Biblioshiny'.", "", lines)
  } else if (identical(ft, "rscript_detection")) {
    lines <- c("Hint: no usable Rscript was found. Install R from https://cran.r-project.org/ or set the Rscript path override.", "", lines)
  } else if (ft %in% c("startup_failed", "startup_timeout")) {
    lines <- c("Hint: inspect the latest process log output in Error details and Startup and action messages. Confirm the selected Rscript has the required packages and the port is free.", "", lines)
  }
  paste(lines, collapse = "\n")
}

set_result_text <- function(results, name, text) {
  item <- tryCatch(results[[name]], error = function(e) NULL)
  if (!is.null(item)) {
    tryCatch(item$setContent(paste(text, collapse = "\n")),
             error = function(e) NULL)
  }
  invisible(NULL)
}

render_action_result <- function(results, action, res, config = NULL) {
  if (is.null(res) || !is.list(res)) {
    res <- list(ok = FALSE, error = "The action returned no result.", failureType = "internal")
  }
  status_lines <- character()
  if (identical(action, "open")) {
    if (isTRUE(res$ok) && isTRUE(res$duplicate)) {
      status_lines <- c("Application status: RUNNING (existing managed session reused)", res$messages %||% character())
    } else if (isTRUE(res$ok)) {
      status_lines <- c("Application status: RUNNING",
                        "Biblioshiny is already ready in an independent Rscript process. The browser is opened only after the HTTP server responded.")
    } else {
      status_lines <- c(paste0("Application status: FAILED TO START",
                               if (!is.null(res$failureType)) paste0(" (", res$failureType, ")") else ""))
      if (!is.null(res$error)) status_lines <- c(status_lines, res$error)
    }
  } else if (identical(action, "stop")) {
    if (isTRUE(res$ok)) {
      status_lines <- c(if (isTRUE(res$stopped)) "Application status: STOPPED" else "Application status: NOT RUNNING",
                        res$message %||% character())
    } else {
      status_lines <- c("Application status: ERROR WHILE STOPPING", res$error %||% "Unknown stop error.")
    }
  } else if (identical(action, "status")) {
    if (isTRUE(res$running)) {
      status_lines <- c(
        paste0("Application status: RUNNING",
               if (isTRUE(res$ready)) " (HTTP server ready)" else " (HTTP server not responding)")
      )
      if (!isTRUE(res$ready)) {
        status_lines <- c(status_lines,
                          paste0("Readiness: not ready",
                                 if (!is.null(res$ready_detail$status)) paste0(" (HTTP ", res$ready_detail$status, ")") else "",
                                 if (!is.null(res$ready_detail$error)) paste0(" - ", res$ready_detail$error) else ""))
      }
    } else {
      status_lines <- c("Application status: NOT RUNNING")
    }
  } else if (identical(action, "existing")) {
    if (isTRUE(res$ok) && isTRUE(res$opened)) {
      status_lines <- c("Application status: RUNNING (existing session opened)", res$message %||% character())
    } else {
      status_lines <- c("Application status: NO SESSION OPENED", res$error %||% "Unknown error.")
    }
  } else {
    status_lines <- c("Application status: UNKNOWN")
  }

  set_result_text(results, "applicationStatus", paste(status_lines, collapse = "\n"))
  set_result_text(results, "serverInfo", format_server_info(res, config))
  set_result_text(results, "startupMessages", format_startup_messages(res))
  set_result_text(results, "errorDetails", format_error_details(res))
  set_result_text(results, "troubleshooting", format_troubleshooting(res, config))
  invisible(NULL)
}

render_welcome <- function(results, config = NULL, config_error = NULL) {
  status_lines <- c("Application status: READY TO START (no action run yet)")
  if (!is.null(config_error)) {
    status_lines <- c("Application status: CONFIGURATION ERROR", config_error)
  }
  set_result_text(results, "applicationStatus", paste(status_lines, collapse = "\n"))
  info <- list(sourceVersion = source_version_label())
  set_result_text(results, "serverInfo", format_server_info(info, config))
  set_result_text(results, "startupMessages",
                  paste(
                    "Click 'Open Biblioshiny' to start the customized Biblioshiny server in a separate Rscript process.",
                    "The browser opens only after the server answers over HTTP.",
                    "Configure Biblio AI from Biblioshiny's web settings after the application opens.",
                    "The Shiny process is detached and survives closing jamovi; use 'Stop Biblioshiny' to end it.",
                    sep = "\n"
                  ))
  set_result_text(results, "errorDetails",
                  if (!is.null(config_error)) config_error else "No errors.")
  set_result_text(results, "troubleshooting", format_troubleshooting(list(), config))
  invisible(NULL)
}

biblioshinyClass <- if (requireNamespace('jmvcore', quietly = TRUE)) R6::R6Class(
  "biblioshinyClass",
  inherit = biblioshinyBase,
  private = list(
    .run = function() {
      opts <- self$options
      action_flags <- c(
        open = isTRUE(option_value(opts, "openBiblioshiny", FALSE)),
        stop = isTRUE(option_value(opts, "stopBiblioshiny", FALSE)),
        status = isTRUE(option_value(opts, "checkServerStatus", FALSE)),
        existing = isTRUE(option_value(opts, "openExistingSession", FALSE))
      )

      config <- tryCatch(config_from_options(opts), error = function(e) e)
      config_error <- if (inherits(config, "error")) conditionMessage(config) else NULL
      cfg <- if (is.null(config_error)) config else NULL

      any_action <- any(action_flags)
      if (!any_action) {
        render_welcome(self$results, cfg, config_error)
        return()
      }

      if (!is.null(config_error)) {
        res <- list(
          ok = FALSE, error = config_error, failureType = "configuration",
          sourceVersion = source_version_label()
        )
        action <- names(action_flags)[action_flags][1]
        render_action_result(self$results, action, res, cfg)
        return()
      }

      action <- names(action_flags)[action_flags][1]
      res <- tryCatch({
        if (identical(action, "open")) {
          launch_biblioshiny(cfg, run_preflight = TRUE, open_browser = TRUE)
        } else if (identical(action, "stop")) {
          out <- stop_biblioshiny()
          out$sourceVersion <- source_version_label()
          out
        } else if (identical(action, "status")) {
          get_status(cfg, cleanup_stale = TRUE)
        } else {
          out <- open_existing_session(cfg)
          out$sourceVersion <- source_version_label()
          out
        }
      }, error = function(e) {
        list(ok = FALSE, error = conditionMessage(e), failureType = "internal",
             sourceVersion = source_version_label())
      })

      render_action_result(self$results, action, res, cfg)
    }
  )
)
