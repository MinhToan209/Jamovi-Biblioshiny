test_that("setup script accepts help, rejects bad arguments, and reports offline failures", {
  root <- package_source_root()
  skip_if(is.null(root), "package source root not found")
  script <- file.path(root, "inst", "scripts", "setup_dependencies.R")
  skip_if(!file.exists(script), "setup script missing")

  help <- run_command(rscript_bin(), c("--vanilla", script, "--help"), timeout = 15)
  expect_equal(help$status, 0L)
  expect_true(grepl("Usage: setup_dependencies.R", help$stdout, fixed = TRUE))

  bad <- run_command(rscript_bin(), c("--vanilla", script, "--not-an-option"), timeout = 15)
  expect_gt(bad$status, 0L)
  expect_true(grepl("Unknown argument", paste(bad$stderr, bad$stdout), fixed = TRUE))

  td <- temp_data_dir()
  on.exit(unlink(td, recursive = TRUE, force = TRUE), add = TRUE)
  pkg_dir <- file.path(td, "offline-source")
  lib <- file.path(td, "lib")
  dir.create(file.path(pkg_dir, "R"), recursive = TRUE)
  dir.create(file.path(pkg_dir, "inst", "biblioshiny"), recursive = TRUE)
  writeLines(c(
    "Package: bibliometrix",
    "Type: Package",
    "Title: Offline test source",
    "Version: 5.4.1.9001",
    "Description: Fake package used to exercise setup failure paths.",
    "License: GPL-3",
    "Encoding: UTF-8",
    "Depends: R (>= 3.5.0)",
    "Imports: stats, definitelynotapackage"
  ), file.path(pkg_dir, "DESCRIPTION"))
  writeLines("export(biblioshiny)", file.path(pkg_dir, "NAMESPACE"))
  writeLines("biblioshiny <- function(...) invisible(TRUE)",
             file.path(pkg_dir, "R", "biblioshiny.R"))
  writeLines("ollama_ai <- function(...) NULL",
             file.path(pkg_dir, "inst", "biblioshiny", "biblioAI.R"))

  res <- with_env(c(JBIBLIOMETRIX_DATA_DIR = td), {
    run_command(rscript_bin(), c(
      "--vanilla", script, "--offline",
      paste0("--library=", lib),
      paste0("--source=", pkg_dir)
    ), timeout = 30)
  })
  expect_gt(res$status, 0L)
  output <- paste(res$stderr, res$stdout)
  expect_true(grepl("Offline mode cannot download missing packages", output, fixed = TRUE))
  expect_true(grepl("definitelynotapackage", output, fixed = TRUE))

  missing_source <- with_env(c(JBIBLIOMETRIX_DATA_DIR = td), {
    run_command(rscript_bin(), c(
      "--vanilla", script, "--skip-cran",
      paste0("--library=", lib),
      paste0("--source=", file.path(td, "does-not-exist"))
    ), timeout = 30)
  })
  expect_gt(missing_source$status, 0L)
  expect_true(grepl("Pinned biblioshiny_ollama source package not found",
                    paste(missing_source$stderr, missing_source$stdout), fixed = TRUE))
})

test_that("setup script installs a pinned local package into the dedicated library", {
  root <- package_source_root()
  skip_if(is.null(root), "package source root not found")
  script <- file.path(root, "inst", "scripts", "setup_dependencies.R")
  skip_if(!file.exists(script), "setup script missing")

  required_app <- setdiff(APP_REQUIRED_PACKAGES, c("bibliometrix", BASE_PACKAGES))
  installed_names <- rownames(utils::installed.packages())
  missing_app <- setdiff(required_app, installed_names)
  skip_if(length(missing_app) > 0L,
          paste("System R is missing app packages for the local setup test:",
                paste(missing_app, collapse = ", ")))

  td <- temp_data_dir()
  on.exit(unlink(td, recursive = TRUE, force = TRUE), add = TRUE)
  pkg_dir <- file.path(td, "local-source")
  lib <- file.path(td, "R-library")
  dir.create(file.path(pkg_dir, "R"), recursive = TRUE)
  dir.create(file.path(pkg_dir, "inst", "biblioshiny"), recursive = TRUE)
  version <- source_version()
  writeLines(c(
    "Package: bibliometrix",
    "Type: Package",
    "Title: Fake customized bibliometrix for setup tests",
    "Version: 5.4.1.9001",
    "Description: Fake package used only to verify local setup installation.",
    "License: GPL-3",
    "Encoding: UTF-8",
    "Depends: R (>= 3.5.0)",
    "Imports: stats"
  ), file.path(pkg_dir, "DESCRIPTION"))
  writeLines("export(biblioshiny)", file.path(pkg_dir, "NAMESPACE"))
  writeLines("biblioshiny <- function(...) invisible(TRUE)",
             file.path(pkg_dir, "R", "biblioshiny.R"))
  writeLines("ollama_ai <- function(...) NULL",
             file.path(pkg_dir, "inst", "biblioshiny", "biblioAI.R"))

  res <- with_env(c(JBIBLIOMETRIX_DATA_DIR = td), {
    run_command(rscript_bin(), c(
      "--vanilla", script, "--skip-cran",
      paste0("--library=", lib),
      paste0("--source=", pkg_dir)
    ), timeout = 90)
  })
  output <- paste(res$stderr, res$stdout)
  expect_equal(res$status, 0L, info = output)
  expect_true(grepl("Customized bibliometrix 5.4.1.9001 installed successfully", output, fixed = TRUE))
  expect_true(dir.exists(file.path(lib, "bibliometrix")))
  expect_true(file.exists(file.path(lib, "bibliometrix", "biblioshiny", "biblioAI.R")))
  expect_false(dir.exists(file.path(lib, "jBibliometrix")))

  second <- with_env(c(JBIBLIOMETRIX_DATA_DIR = td), {
    run_command(rscript_bin(), c(
      "--vanilla", script, "--skip-cran",
      paste0("--library=", lib),
      paste0("--source=", pkg_dir)
    ), timeout = 90)
  })
  second_output <- paste(second$stderr, second$stdout)
  expect_equal(second$status, 0L, info = second_output)
  expect_true(grepl("is already installed in the dedicated library", second_output, fixed = TRUE))
})
