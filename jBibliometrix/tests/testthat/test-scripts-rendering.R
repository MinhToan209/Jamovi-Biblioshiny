test_that("launcher script rejects malformed, unknown, and incomplete arguments", {
  root <- package_source_root()
  skip_if(is.null(root), "package source root not found")
  launcher <- file.path(root, "inst", "scripts", "launch_biblioshiny.R")
  skip_if(!file.exists(launcher), "launcher script missing")

  bad <- run_command(rscript_bin(), c("--vanilla", launcher, "--bogus=1"), timeout = 15)
  expect_false(is.na(bad$status))
  expect_gt(bad$status, 0L)
  expect_true(grepl("Unknown launcher argument", paste(bad$stderr, bad$stdout), fixed = TRUE))

  missing_lib <- run_command(rscript_bin(), c(
    "--vanilla", launcher,
    "--host=127.0.0.1", "--port=3838",
    "--library=/definitely/not/a/real/library",
    "--instance-token=abcdefghijklmnop"
  ), timeout = 15)
  expect_gt(missing_lib$status, 0L)
  expect_true(grepl("Dedicated R library does not exist",
                    paste(missing_lib$stderr, missing_lib$stdout), fixed = TRUE))

  missing_token <- run_command(rscript_bin(), c(
    "--vanilla", launcher,
    "--host=127.0.0.1", "--port=3838",
    "--library=/tmp"
  ), timeout = 15)
  expect_gt(missing_token$status, 0L)
  expect_true(grepl("Missing required launcher arguments: --instance-token",
                    paste(missing_token$stderr, missing_token$stdout), fixed = TRUE))
})

test_that("standalone stop script refuses to kill unrelated processes and removes stale state", {
  skip_on_os("windows")
  root <- package_source_root()
  skip_if(is.null(root), "package source root not found")
  stop_script <- file.path(root, "inst", "scripts", "stop_biblioshiny.R")
  skip_if(!file.exists(stop_script), "stop script missing")
  sleep_bin <- Sys.which("sleep")
  if (!nzchar(sleep_bin)) sleep_bin <- "/bin/sleep"
  skip_if(!file.exists(sleep_bin), "sleep binary unavailable")

  td <- temp_data_dir()
  on.exit(unlink(td, recursive = TRUE, force = TRUE), add = TRUE)
  unrelated <- processx::process$new(sleep_bin, "30", cleanup = TRUE)
  on.exit(try(unrelated$kill(), silent = TRUE), add = TRUE)
  state_path <- file.path(td, "biblioshiny_state.json")
  writeLines(jsonlite::toJSON(list(
    pid = as.integer(unrelated$get_pid()),
    instanceToken = new_instance_token(),
    host = "127.0.0.1", port = 3838L,
    browserUrl = "http://127.0.0.1:3838"
  ), auto_unbox = TRUE), state_path)

  res <- run_command(rscript_bin(), c("--vanilla", stop_script,
                                      paste0("--data-dir=", td), "--timeout=1"),
                     timeout = 15)
  expect_equal(res$status, 0L)
  expect_true(grepl("Refusing to stop PID", res$stdout, fixed = TRUE))
  expect_true(grepl("Removing stale metadata only", res$stdout, fixed = TRUE))
  expect_true(unrelated$is_alive())
  expect_false(file.exists(state_path))

  none <- run_command(rscript_bin(), c("--vanilla", stop_script,
                                       paste0("--data-dir=", td)),
                      timeout = 15)
  expect_equal(none$status, 0L)
  expect_true(grepl("No managed Biblioshiny session metadata found", none$stdout, fixed = TRUE))
})

test_that("launcher passes arguments and Shiny options without module Ollama settings", {
  root <- package_source_root()
  skip_if(is.null(root), "package source root not found")
  if (!requireNamespace("shiny", quietly = TRUE)) skip("shiny is not installed for this R")
  launcher <- file.path(root, "inst", "scripts", "launch_biblioshiny.R")
  skip_if(!file.exists(launcher), "launcher script missing")

  td <- temp_data_dir()
  on.exit(unlink(td, recursive = TRUE, force = TRUE), add = TRUE)
  pkg_dir <- file.path(td, "fake-bibliometrix")
  lib <- file.path(td, "lib")
  dir.create(file.path(pkg_dir, "R"), recursive = TRUE)
  dir.create(file.path(pkg_dir, "inst", "biblioshiny"), recursive = TRUE)
  dir.create(lib, recursive = TRUE)
  writeLines(c(
    "Package: bibliometrix",
    "Type: Package",
    "Title: Fake bibliometrix for launcher tests",
    "Version: 5.4.1.9001",
    "Description: Fake bibliometrix used only to test the standalone launcher.",
    "License: GPL-3",
    "Encoding: UTF-8"
  ), file.path(pkg_dir, "DESCRIPTION"))
  writeLines("export(biblioshiny)", file.path(pkg_dir, "NAMESPACE"))
  writeLines("ollama_ai <- function(...) NULL",
             file.path(pkg_dir, "inst", "biblioshiny", "biblioAI.R"))
  writeLines(c(
    "biblioshiny <- function(host = '127.0.0.1', port = 3838, launch.browser = TRUE,",
    "                         maxUploadSize = 500, max.rows = Inf) {",
    "  record <- Sys.getenv('JBIB_TEST_RECORD', '')",
    "  if (nzchar(record)) {",
    "    writeLines(c(",
    "      paste0('host=', host),",
    "      paste0('port=', port),",
    "      paste0('launch.browser=', launch.browser),",
    "      paste0('maxUploadSize=', maxUploadSize),",
    "      paste0('shiny.maxRequestSize=', getOption('shiny.maxRequestSize', '')),",
    "      paste0('shiny.host=', getOption('shiny.host', '')),",
    "      paste0('shiny.port=', getOption('shiny.port', ''))",
    "    ), record)",
    "  }",
    "  if (identical(Sys.getenv('JBIB_TEST_FAIL', ''), '1')) stop('simulated shiny failure')",
    "  invisible(TRUE)",
    "}"
  ), file.path(pkg_dir, "R", "biblioshiny.R"))

  r_bin <- file.path(R.home("bin"), "R")
  if (!file.exists(r_bin)) r_bin <- file.path(R.home("bin"), "Rscript")
  install <- run_command(r_bin, c("CMD", "INSTALL", "--no-multiarch", "--no-docs",
                                  "--no-help", "--no-html",
                                  paste0("--library=", lib), pkg_dir),
                         timeout = 90)
  skip_if(!is.null(install$error) || install$status != 0L,
          paste("Could not install fake package:", install$stderr))

  record <- file.path(td, "record.txt")
  res <- with_env(c(JBIB_TEST_RECORD = record), {
    run_command(rscript_bin(), c(
      "--vanilla", launcher,
      "--host=127.0.0.1", "--port=45678",
      paste0("--library=", lib),
      "--max-upload-mb=321",
      "--instance-token=abcdefghijklmnop"
    ), timeout = 30)
  })
  expect_equal(res$status, 0L)
  lines <- readLines(record, warn = FALSE)
  expect_true("host=127.0.0.1" %in% lines)
  expect_true("port=45678" %in% lines)
  expect_true("launch.browser=FALSE" %in% lines)
  expect_true("maxUploadSize=321" %in% lines)
  expect_true(paste0("shiny.maxRequestSize=", 321 * 1024^2) %in% lines)
  expect_true("shiny.host=127.0.0.1" %in% lines)
  expect_true("shiny.port=45678" %in% lines)

  fail <- with_env(c(JBIB_TEST_RECORD = "", JBIB_TEST_FAIL = "1"), {
    run_command(rscript_bin(), c(
      "--vanilla", launcher,
      "--host=127.0.0.1", "--port=45680",
      paste0("--library=", lib),
      "--instance-token=abcdefghijklmnop"
    ), timeout = 30)
  })
  expect_gt(fail$status, 0L)
  expect_true(grepl("simulated shiny failure", fail$stderr, fixed = TRUE))
})

test_that("jamovi analysis class renders welcome, live status, and error/troubleshooting panels", {
  td <- temp_data_dir()
  root <- package_source_root()
  skip_if(is.null(root), "package source root not found")
  on.exit({
    unlink(td, recursive = TRUE, force = TRUE)
  }, add = TRUE)
  port <- free_port()
  with_env(c(JBIBLIOMETRIX_DATA_DIR = td, JBIBLIOMETRIX_RESOURCE_ROOT = root), {
    opts <- biblioshinyOptions$new(
      host = "127.0.0.1", port = port, rscriptPath = rscript_bin(),
      maxUploadSizeMB = 500,
      browser = "none", startupTimeoutSec = 5
    )
    analysis <- biblioshinyClass$new(options = opts)
    analysis$.__enclos_env__$private$.run()
    r <- analysis$results
    expect_true(grepl("READY TO START", r$applicationStatus$asString(), fixed = TRUE))
    expect_true(grepl("R executable:", r$serverInfo$asString(), fixed = TRUE))
    expect_true(grepl("5.4.1.9001", r$serverInfo$asString(), fixed = TRUE))
    expect_true(grepl("Click 'Open Biblioshiny'", r$startupMessages$asString(), fixed = TRUE))

    status_opts <- biblioshinyOptions$new(
      checkServerStatus = TRUE,
      host = "127.0.0.1", port = port, rscriptPath = rscript_bin(),
      maxUploadSizeMB = 500,
      browser = "none", startupTimeoutSec = 5
    )
    status_analysis <- biblioshinyClass$new(options = status_opts)
    status_analysis$.__enclos_env__$private$.run()
    sr <- status_analysis$results
    expect_true(grepl("NOT RUNNING", sr$applicationStatus$asString(), fixed = TRUE))
    expect_true(grepl("Biblioshiny source version: 5.4.1.9001", sr$serverInfo$asString(), fixed = TRUE))

    render_action_result(sr, "open", list(
      ok = FALSE,
      failureType = "port_in_use",
      error = "Port 3838 on 127.0.0.1 is already in use by another process.",
      rscript = list(path = rscript_bin(), version = "Rscript (R) version 4.6.0"),
      sourceVersion = "5.4.1.9001 (upstream 56574a4)",
       messages = "Attempted launch.",
       warnings = character()
    ))
    expect_true(grepl("FAILED TO START (port_in_use)", sr$applicationStatus$asString(), fixed = TRUE))
    expect_true(grepl("Port 3838", sr$errorDetails$asString(), fixed = TRUE))
    expect_true(grepl("Hint: the configured port is occupied", sr$troubleshooting$asString(), fixed = TRUE))

    bad_opts <- biblioshinyOptions$new(
      openBiblioshiny = TRUE, host = "bad host", port = port,
       rscriptPath = "",
      maxUploadSizeMB = 500, browser = "none", startupTimeoutSec = 5
    )
    bad_analysis <- biblioshinyClass$new(options = bad_opts)
    bad_analysis$.__enclos_env__$private$.run()
    br <- bad_analysis$results
    expect_true(grepl("FAILED TO START (configuration)", br$applicationStatus$asString(), fixed = TRUE))
    expect_true(grepl("Invalid host", br$errorDetails$asString(), fixed = TRUE))
    expect_false(file.exists(state_file()))
  })
})
