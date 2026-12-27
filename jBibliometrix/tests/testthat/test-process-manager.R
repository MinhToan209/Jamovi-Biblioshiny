test_that("launch, duplicate prevention, existing session, status, and stop work with a detached process", {
  td <- temp_data_dir()
  root <- make_fake_root()
  record <- file.path(td, "record.txt")
  on.exit(unlink(c(td, root), recursive = TRUE, force = TRUE), add = TRUE)
  port <- free_port()
  with_fake_environment({
    cfg <- fake_config(port = port, browser = "none")
    first <- launch_biblioshiny(cfg, run_preflight = FALSE, open_browser = FALSE,
                                poll_interval = 0.05)
    expect_true(first$ok)
    expect_false(first$duplicate)
    expect_true(first$ready)
    expect_equal(first$url, paste0("http://127.0.0.1:", port))
    expect_true(process_is_alive(first$pid))
    expect_true(state_identity_ok(first$state))
    expect_true(file.exists(state_file()))
    expect_true(grepl("fake launch args", first$logTail, fixed = TRUE))
    expect_true(file.exists(record))
    recorded <- paste(readLines(record, warn = FALSE), collapse = "\n")
    expect_true(grepl("--instance-token=", recorded, fixed = TRUE))
    expect_true(grepl(paste0("R_LIBS=", path.expand(file.path(td, "R-library"))),
                      recorded, fixed = TRUE))
    expect_false(grepl("jamovi", recorded, fixed = TRUE))

    second <- launch_biblioshiny(cfg, run_preflight = FALSE, open_browser = FALSE,
                                 poll_interval = 0.05)
    expect_true(second$ok)
    expect_true(second$duplicate)
    expect_equal(second$pid, first$pid)
    expect_equal(second$url, first$url)

    status <- get_status(cfg)
    expect_true(status$ok)
    expect_true(status$running)
    expect_true(status$ready)
    expect_equal(status$state$pid, first$pid)
    expect_equal(status$sourceVersionValue, "5.4.1.9001")

    opened <- character()
    existing <- open_existing_session(cfg, opener = function(url) {
      opened <<- c(opened, url)
      list(ok = TRUE, error = NULL)
    })
    expect_true(existing$ok)
    expect_true(existing$opened)
    expect_equal(existing$pid, first$pid)
    expect_equal(opened, first$url)

    stopped <- stop_biblioshiny(timeout = 3)
    expect_true(stopped$ok)
    expect_true(stopped$stopped)
    expect_false(process_is_alive(first$pid))
    expect_false(file.exists(state_file()))
    expect_false(port_is_in_use("127.0.0.1", port, timeout = 0.2))

    stopped_again <- stop_biblioshiny(timeout = 1)
    expect_true(stopped_again$ok)
    expect_false(stopped_again$stopped)

    none <- open_existing_session(cfg, opener = function(url) list(ok = TRUE, error = NULL))
    expect_false(none$ok)
    expect_false(none$opened)
  }, data_dir = td, root = root, env = list(
    JBIB_FAKE_MODE = "ok",
    JBIB_FAKE_RECORD = record,
    R_HOME = "/Applications/jamovi.app/Contents/Frameworks/R.framework/Resources",
    R_LIBS = "/Applications/jamovi.app/Contents/Resources/modules/base/R",
    JAMOVI_MODULES_PATH = "/Applications/jamovi.app/Contents/Resources/modules"
  ))
})

test_that("browser launch happens only after HTTP readiness and browser failures are warnings", {
  td <- temp_data_dir()
  root <- make_fake_root()
  on.exit(unlink(c(td, root), recursive = TRUE, force = TRUE), add = TRUE)
  with_fake_environment({
    cfg <- fake_config(port = free_port(), browser = "system")
    opener_calls <- list()
    opener <- function(url) {
      opener_calls[[length(opener_calls) + 1L]] <<- list(
        url = url,
        ready = isTRUE(http_ready(url, timeout = 1)$ok)
      )
      list(ok = TRUE, error = NULL)
    }
    launched <- launch_biblioshiny(cfg, run_preflight = FALSE, open_browser = TRUE,
                                   opener = opener, poll_interval = 0.05)
    expect_true(launched$ok)
    expect_length(opener_calls, 1L)
    expect_true(opener_calls[[1]]$ready)
    expect_equal(opener_calls[[1]]$url, launched$url)
    expect_equal(launched$browser$ok, TRUE)
    expect_false(any(grepl("Browser could not be opened", launched$warnings, fixed = TRUE)))
    stop_biblioshiny(timeout = 3)

    failing_opener <- function(url) list(ok = FALSE, error = "simulated browser failure")
    launched2 <- launch_biblioshiny(cfg, run_preflight = FALSE, open_browser = TRUE,
                                    opener = failing_opener, poll_interval = 0.05)
    expect_true(launched2$ok)
    expect_true(launched2$ready)
    expect_false(launched2$browser$ok)
    expect_true(any(grepl("simulated browser failure", launched2$warnings, fixed = TRUE)))
    stop_biblioshiny(timeout = 3)

    cfg_none <- fake_config(port = free_port(), browser = "none")
    called <- FALSE
    launched3 <- launch_biblioshiny(cfg_none, run_preflight = FALSE, open_browser = TRUE,
                                    opener = function(url) {
                                      called <<- TRUE
                                      list(ok = TRUE, error = NULL)
                                    }, poll_interval = 0.05)
    expect_true(launched3$ok)
    expect_false(called)
    stop_biblioshiny(timeout = 3)
  }, data_dir = td, root = root, env = list(JBIB_FAKE_MODE = "ok"))
})

test_that("an occupied port is detected and no process is spawned or unmanaged process killed", {
  td <- temp_data_dir()
  root <- make_fake_root()
  fixture <- start_http_fixture(mode = "biblioshiny")
  on.exit({
    fixture$stop()
    unlink(c(td, root), recursive = TRUE, force = TRUE)
  }, add = TRUE)
  with_fake_environment({
    cfg <- fake_config(port = fixture$port)
    called <- FALSE
    res <- launch_biblioshiny(cfg, run_preflight = FALSE, open_browser = TRUE,
                              opener = function(url) {
                                called <<- TRUE
                                list(ok = TRUE, error = NULL)
                              }, poll_interval = 0.05)
    expect_false(res$ok)
    expect_equal(res$failureType, "port_in_use")
    expect_true(grepl("already in use", res$error, fixed = TRUE))
    expect_false(called)
    expect_false(file.exists(state_file()))
    expect_true(fixture$proc$is_alive())
    expect_true(port_is_in_use("127.0.0.1", fixture$port, timeout = 0.5))
  }, data_dir = td, root = root, env = list(JBIB_FAKE_MODE = "ok"))
})

test_that("stale dead PIDs are cleaned and unrelated live PIDs are never killed", {
  skip_on_os("windows")
  td <- temp_data_dir()
  root <- make_fake_root()
  on.exit(unlink(c(td, root), recursive = TRUE, force = TRUE), add = TRUE)
  sleep_bin <- Sys.which("sleep")
  if (!nzchar(sleep_bin)) sleep_bin <- "/bin/sleep"
  skip_if(!file.exists(sleep_bin), "sleep binary unavailable")

  with_fake_environment({
    dead <- processx::run(sleep_bin, "0.1")
    dead_pid <- 99999999L
    # Spawn a short-lived process and wait until it has definitely exited.
    short <- processx::process$new(sleep_bin, "0.1", cleanup = TRUE)
    dead_pid <- short$get_pid()
    short$wait()
    expect_false(process_is_alive(dead_pid))
    write_state(list(pid = as.integer(dead_pid),
                     instanceToken = new_instance_token(),
                     host = "127.0.0.1", port = 3838L,
                     browserUrl = "http://127.0.0.1:3838"))
    inspection <- inspect_managed_state()
    expect_true(inspection$stale)
    expect_equal(inspection$reason, "process_exited")
    cleaned <- stop_biblioshiny(timeout = 1)
    expect_true(cleaned$ok)
    expect_false(cleaned$stopped)
    expect_true(cleaned$staleCleaned)
    expect_false(file.exists(state_file()))

    unrelated <- processx::process$new(sleep_bin, "30", cleanup = TRUE)
    on.exit(try(unrelated$kill(), silent = TRUE), add = TRUE)
    foreign_token <- new_instance_token()
    write_state(list(pid = as.integer(unrelated$get_pid()),
                     instanceToken = foreign_token,
                     host = "127.0.0.1", port = 3839L,
                     browserUrl = "http://127.0.0.1:3839"))
    inspection2 <- inspect_managed_state()
    expect_true(inspection2$stale)
    expect_equal(inspection2$reason, "pid_identity_mismatch")
    expect_true(grepl("will not be stopped", inspection2$error, fixed = TRUE))
    stopped <- stop_biblioshiny(timeout = 1)
    expect_true(stopped$ok)
    expect_false(stopped$stopped)
    expect_true(stopped$staleCleaned)
    expect_true(unrelated$is_alive())
    expect_false(file.exists(state_file()))

    # A stale state is also cleaned by a fresh launch, which then starts normally.
    write_state(list(pid = as.integer(dead_pid),
                     instanceToken = new_instance_token(),
                     host = "127.0.0.1", port = 3838L,
                     browserUrl = "http://127.0.0.1:3838"))
    cfg <- fake_config(port = free_port(), startupTimeoutSec = 10)
    launched <- launch_biblioshiny(cfg, run_preflight = FALSE, open_browser = FALSE,
                                   poll_interval = 0.05)
    expect_true(launched$ok)
    expect_true(any(grepl("Removed stale session metadata", launched$messages, fixed = TRUE)))
    stop_biblioshiny(timeout = 3)
  }, data_dir = td, root = root, env = list(JBIB_FAKE_MODE = "ok"))
})

test_that("startup failure is reported with logs and no stale state or process", {
  td <- temp_data_dir()
  root <- make_fake_root()
  on.exit(unlink(c(td, root), recursive = TRUE, force = TRUE), add = TRUE)
  with_fake_environment({
    cfg <- fake_config(port = free_port(), startupTimeoutSec = 10)
    res <- launch_biblioshiny(cfg, run_preflight = FALSE, open_browser = FALSE,
                              poll_interval = 0.05)
    expect_false(res$ok)
    expect_equal(res$failureType, "startup_failed")
    expect_true(grepl("exited before becoming ready", res$error, fixed = TRUE))
    expect_true(grepl("simulated immediate exit", res$logTail, fixed = TRUE))
    expect_false(file.exists(state_file()))
    expect_false(process_is_alive(res$state$pid))
  }, data_dir = td, root = root, env = list(JBIB_FAKE_MODE = "exit"))
})

test_that("startup timeout kills only the newly launched managed process and cleans state", {
  td <- temp_data_dir()
  root <- make_fake_root()
  on.exit(unlink(c(td, root), recursive = TRUE, force = TRUE), add = TRUE)
  with_fake_environment({
    cfg <- fake_config(port = free_port(), startupTimeoutSec = 0.7)
    res <- launch_biblioshiny(cfg, run_preflight = FALSE, open_browser = FALSE,
                              poll_interval = 0.05, timeout_override = 0.7)
    expect_false(res$ok)
    expect_equal(res$failureType, "startup_timeout")
    expect_true(grepl("did not become ready", res$error, fixed = TRUE))
    expect_false(file.exists(state_file()))
    expect_false(process_is_alive(res$state$pid))
  }, data_dir = td, root = root, env = list(JBIB_FAKE_MODE = "sleep"))
})

test_that("launch does not start a process when dependency preflight fails", {
  td <- temp_data_dir()
  root <- make_fake_root(version = "0.0.0")
  on.exit(unlink(c(td, root), recursive = TRUE, force = TRUE), add = TRUE)
  with_fake_environment({
    cfg <- fake_config(port = free_port(), startupTimeoutSec = 10)
    res <- launch_biblioshiny(cfg, run_preflight = TRUE, open_browser = FALSE,
                              poll_interval = 0.05)
    expect_false(res$ok)
    expect_equal(res$failureType, "missing_dependencies")
    expect_true(grepl("Dependency preflight failed", res$error, fixed = TRUE))
    expect_false(is.null(res$dependencyCheck))
    expect_true(grepl("setup_dependencies.R", res$setupCommand, fixed = TRUE))
    expect_false(file.exists(state_file()))
  }, data_dir = td, root = root, env = list(JBIB_FAKE_MODE = "ok"))
})

test_that("launch automatically sets up missing dependencies and re-runs preflight", {
  td <- temp_data_dir()
  root <- make_fake_root()
  writeLines("# placeholder intercepted by the fake Rscript",
             file.path(root, "scripts", "setup_dependencies.R"))
  on.exit(unlink(c(td, root), recursive = TRUE, force = TRUE), add = TRUE)
  lib <- file.path(td, "R-library")
  setup_record <- file.path(td, "fake-setup.log")
  env_record <- file.path(td, "fake-rscript-env.log")
  count_file <- file.path(td, "probe-count.txt")
  req <- NULL
  with_env(c(JBIBLIOMETRIX_DATA_DIR = td, JBIBLIOMETRIX_RESOURCE_ROOT = root), {
    req <- required_packages()
  })
  bad_probe <- probe_output_lines(req$names, custom_bm = "0", bm_version = "5.4.1")
  good_probe <- probe_output_lines(req$names, custom_bm = "1", bm_version = "5.4.1.9001")
  real_rscript <- rscript_bin()
  fake_rscript <- file.path(td, "fake-Rscript")
  writeLines(c(
    "#!/bin/sh",
    "if [ \"$1\" = \"--version\" ]; then echo 'Rscript (R) version 4.6.0 (2026-04-24)'; exit 0; fi",
    paste0("printf '%s\\n' \"${R_LIBS:-}\" \"${R_HOME:-}\" \"${JAMOVI_MODULES_PATH:-}\" >> '",
           env_record, "'"),
    "if [ \"$2\" = \"-e\" ]; then",
    paste0("  n=$(cat '", count_file, "' 2>/dev/null || echo 0)"),
    "  n=$((n + 1))",
    paste0("  echo \"$n\" > '", count_file, "'"),
    "  if [ \"$n\" -eq 1 ]; then",
    "    cat <<'JBIBEOF'",
    bad_probe,
    "JBIBEOF",
    "  else",
    "    cat <<'JBIBEOF'",
    good_probe,
    "JBIBEOF",
    "  fi",
    "  exit 0",
    "fi",
    paste0("case \"$2\" in *setup_dependencies.R) printf '%s\\n' \"$*\" > '",
           setup_record, "'; exit 0 ;; esac"),
    paste0("case \"$2\" in *launch_biblioshiny.R) exec '", real_rscript, "' \"$@\" ;; esac"),
    "echo 'unexpected fake Rscript invocation' >&2; exit 3"
  ), fake_rscript)
  Sys.chmod(fake_rscript, "0755")

  with_fake_environment({
    cfg <- fake_config(port = free_port(), browser = "none", startupTimeoutSec = 10)
    cfg$rscriptPath <- fake_rscript
    res <- launch_biblioshiny(cfg, run_preflight = TRUE, open_browser = FALSE,
                              poll_interval = 0.05)
    expect_true(res$ok, info = res$error %||% "")
    expect_true(any(grepl("automatic dependency setup", res$messages, ignore.case = TRUE)))
    expect_true(file.exists(setup_record))
    setup_args <- readLines(setup_record, warn = FALSE)
    expect_true(grepl("setup_dependencies.R", setup_args, fixed = TRUE))
    expect_true(grepl(paste0("--library=", lib), setup_args, fixed = TRUE))
    expect_true(grepl("--source=", setup_args, fixed = TRUE))
    expect_true(grepl("--force", setup_args, fixed = TRUE))
    expect_true(grepl("fake launch args", res$logTail, fixed = TRUE))
    stop_biblioshiny(timeout = 3)
  }, data_dir = td, root = root, env = list(
    JBIB_FAKE_MODE = "ok",
    R_HOME = "/Applications/jamovi.app/Contents/Frameworks/R.framework/Resources",
    R_LIBS = "/Applications/jamovi.app/Contents/Resources/modules/base/R",
    JAMOVI_MODULES_PATH = "/Applications/jamovi.app/Contents/Resources/modules"
  ))

  env_lines <- readLines(env_record, warn = FALSE)
  expect_equal(env_lines[c(1, 4, 7, 10)], rep(path.expand(lib), 4))
  expect_equal(env_lines[c(2, 3, 5, 6, 8, 9, 11, 12)], rep("", 8))
})

test_that("invalid configuration is refused before launching anything", {
  td <- temp_data_dir()
  root <- make_fake_root()
  on.exit(unlink(c(td, root), recursive = TRUE, force = TRUE), add = TRUE)
  with_fake_environment({
    res <- launch_biblioshiny(list(host = "bad host", port = 0), run_preflight = FALSE,
                              open_browser = FALSE)
    expect_false(res$ok)
    expect_equal(res$failureType, "configuration")
    expect_false(file.exists(state_file()))
  }, data_dir = td, root = root, env = list(JBIB_FAKE_MODE = "ok"))
})

test_that("launch works without any Ollama configuration", {
  td <- temp_data_dir()
  root <- make_fake_root()
  on.exit(unlink(c(td, root), recursive = TRUE, force = TRUE), add = TRUE)
  with_fake_environment({
    cfg <- fake_config(port = free_port(), browser = "none", startupTimeoutSec = 10)
    res <- launch_biblioshiny(cfg, run_preflight = FALSE, open_browser = FALSE,
                              poll_interval = 0.05)
    expect_true(res$ok)
    expect_false("ollama" %in% names(res))
    expect_false("ollamaUrl" %in% names(res$state))
    expect_false("ollamaModel" %in% names(res$state))
    stop_biblioshiny(timeout = 3)
  }, data_dir = td, root = root, env = list(JBIB_FAKE_MODE = "ok"))
})
