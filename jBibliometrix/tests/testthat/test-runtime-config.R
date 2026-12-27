test_that("configuration validation accepts valid settings and rejects unsafe values", {
  expect_true(validate_host("127.0.0.1")$ok)
  expect_true(validate_host("localhost")$ok)
  expect_false(validate_host("")$ok)
  expect_false(validate_host("bad host")$ok)
  expect_false(validate_host("http://127.0.0.1")$ok)
  expect_false(validate_host("999.1.1.1")$ok)

  expect_equal(validate_port(3838)$value, 3838L)
  expect_equal(validate_port("65535")$value, 65535L)
  expect_false(validate_port(0)$ok)
  expect_false(validate_port(65536)$ok)
  expect_false(validate_port("abc")$ok)
  expect_false(validate_port(3.5)$ok)

  expect_equal(validate_upload_mb(500)$value, 500L)
  expect_false(validate_upload_mb(0)$ok)
  expect_equal(validate_timeout(60)$value, 60)
  expect_equal(validate_timeout("0.25")$value, 0.25)
  expect_false(validate_timeout(0)$ok)
  expect_true(validate_browser("system")$ok)
  expect_true(validate_browser("")$ok)
  expect_false(validate_browser("chrome")$ok)

  cfg <- validate_config(list(host = "localhost", port = "3838",
                              rscriptPath = "~/bin/Rscript",
                               maxUploadSizeMB = "500",
                              browser = "system", startupTimeoutSec = "60"))
  expect_equal(cfg$host, "localhost")
  expect_equal(cfg$port, 3838L)
  expect_equal(cfg$maxUploadSizeMB, 500L)
  expect_error(validate_config(list(port = 0)), "Port must be")
  expect_error(validate_config(list(host = "bad host")), "Invalid host")
})

test_that("URL helpers handle wildcard hosts and loopback detection", {
  expect_equal(browser_host("0.0.0.0"), "127.0.0.1")
  expect_equal(browser_host("::"), "127.0.0.1")
  expect_equal(browser_host("localhost"), "localhost")
  expect_equal(server_url(list(host = "0.0.0.0", port = 3838)), "http://127.0.0.1:3838")
  expect_true(is_loopback_host("127.0.0.1"))
  expect_true(is_loopback_host("127.0.0.2"))
  expect_true(is_loopback_host("localhost"))
  expect_false(is_loopback_host("0.0.0.0"))
  expect_false(is_loopback_host("192.168.1.5"))
})

test_that("data directories, state files, and locks use the configured data dir", {
  td <- temp_data_dir()
  on.exit(unlink(td, recursive = TRUE, force = TRUE), add = TRUE)
  with_env(c(JBIBLIOMETRIX_DATA_DIR = td), {
    expect_equal(normalizePath(data_dir(), winslash = "/"), normalizePath(td, winslash = "/"))
    expect_true(dir.exists(logs_dir()))
    expect_true(dir.exists(library_dir(create = TRUE)))
    expect_false(file.exists(state_file()))

    rs <- read_state()
    expect_true(rs$ok)
    expect_false(rs$present)

    state <- list(pid = 123L, instanceToken = "token-abcdefghijklmnop",
                  host = "127.0.0.1", port = 3838L, browserUrl = "http://127.0.0.1:3838")
    write_state(state)
    expect_true(file.exists(state_file()))
    loaded <- read_state()
    expect_true(loaded$ok)
    expect_true(loaded$present)
    expect_equal(loaded$state$pid, 123L)
    expect_equal(loaded$state$instanceToken, state$instanceToken)

    expect_true(acquire_lock(timeout = 1))
    expect_false(acquire_lock(timeout = 0.2))
    release_lock()
    expect_true(acquire_lock(timeout = 1))
    release_lock()

    writeLines("{not valid json", state_file())
    corrupt <- read_state()
    expect_false(corrupt$ok)
    expect_true(corrupt$present)
    expect_true(grepl("corrupt", corrupt$error))
    remove_state()
    expect_false(file.exists(state_file()))
  })
})

test_that("source version and pinned upstream metadata are exposed", {
  root <- package_source_root()
  skip_if(is.null(root), "Source checkout root not found")
  with_env(c(JBIBLIOMETRIX_RESOURCE_ROOT = root), {
    expect_equal(source_version(), "5.4.1.9001")
    info <- source_upstream_info()
    expect_equal(info$commit, "56574a42cf60dcce5a8cec848f3210b4fe73c146")
    expect_true(grepl("MinhToan209/biblioshiny_ollama", info$repository, fixed = TRUE))
    expect_true(grepl("5.4.1.9001", source_version_label(), fixed = TRUE))
    expect_true(grepl("56574a4", source_version_label(), fixed = TRUE))
  })
})

test_that("option_value works with plain lists and missing names", {
  expect_equal(option_value(list(a = 1), "a", 2), 1)
  expect_equal(option_value(list(), "a", 2), 2)
  expect_equal(option_value(NULL, "a", 2), 2)
  expect_equal(option_value(list(a = ""), "a", "fallback"), "")
})
