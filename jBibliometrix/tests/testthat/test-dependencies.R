test_that("Rscript detection validates explicit overrides and standard paths", {
  actual <- rscript_bin()
  check <- validate_rscript(actual, timeout = 10)
  expect_true(check$ok)
  expect_true(nzchar(check$version))
  expect_true(grepl("Rscript|R version|version", check$version, ignore.case = TRUE))

  missing <- validate_rscript(file.path(tempdir(), "no-such-Rscript-file"))
  expect_false(missing$ok)
  expect_true(grepl("does not exist", missing$error))

  expect_error(detect_rscript(explicit = file.path(tempdir(), "no-such-Rscript-file")),
               "override is not usable")

  td <- temp_data_dir()
  on.exit(unlink(td, recursive = TRUE, force = TRUE), add = TRUE)
  path1 <- file.path(td, "path1")
  path2 <- file.path(td, "path2")
  dir.create(path1)
  dir.create(path2)
  candidate1 <- file.path(path1, "Rscript")
  candidate2 <- file.path(path2, "Rscript")
  file.create(candidate1)
  file.create(candidate2)
  std1 <- file.path(td, "standard-Rscript")
  std2 <- file.path(td, "standard-Rscript-2")
  file.create(std1)
  file.create(std2)

  calls <- character()
  validator <- function(path) {
    norm <- normalizePath(path, winslash = "/", mustWork = FALSE)
    calls <<- c(calls, norm)
    if (identical(norm, normalizePath(candidate2, winslash = "/", mustWork = FALSE))) {
      return(list(ok = TRUE, path = norm, version = "Rscript (R) version 9.9.9", error = NULL))
    }
    list(ok = FALSE, path = norm, version = "", error = "not usable")
  }
  found <- detect_rscript(explicit = "", path = paste(path1, path2, sep = .Platform$path.sep),
                          platform = "Linux", standard_candidates = c(std1, std2),
                          validator = validator)
  expect_equal(found$source, "PATH")
  expect_equal(normalizePath(found$path, winslash = "/"),
               normalizePath(candidate2, winslash = "/"))
  expect_equal(found$version, "Rscript (R) version 9.9.9")
  expect_lt(match(normalizePath(candidate1, winslash = "/", mustWork = FALSE), calls),
            match(normalizePath(candidate2, winslash = "/", mustWork = FALSE), calls))

  calls <- character()
  validator_std <- function(path) {
    norm <- normalizePath(path, winslash = "/", mustWork = FALSE)
    calls <<- c(calls, norm)
    if (identical(norm, normalizePath(std1, winslash = "/", mustWork = FALSE))) {
      return(list(ok = TRUE, path = norm, version = "Rscript (R) version 8.8.8", error = NULL))
    }
    list(ok = FALSE, path = norm, version = "", error = "not usable")
  }
  found_std <- detect_rscript(explicit = "", path = paste(path1, path2, sep = .Platform$path.sep),
                              platform = "Linux", standard_candidates = c(std1, std2),
                              validator = validator_std)
  expect_equal(found_std$source, "standard")
  expect_equal(normalizePath(found_std$path, winslash = "/"),
               normalizePath(std1, winslash = "/"))

  found_override <- detect_rscript(
    explicit = candidate1, path = path2, platform = "Linux",
    standard_candidates = std1,
    validator = function(path) list(ok = TRUE, path = normalizePath(path, winslash = "/"),
                                    version = "override-version", error = NULL)
  )
  expect_equal(found_override$source, "override")
  expect_equal(found_override$version, "override-version")

  expect_error(detect_rscript(explicit = "", path = "", platform = "Linux",
                              standard_candidates = character(),
                              validator = function(path) list(ok = FALSE, error = "no")),
               "No usable standalone Rscript executable")
  expect_error(detect_rscript(explicit = "", path = "", platform = "Linux",
                              standard_candidates = character(),
                              validator = function(path) list(ok = FALSE, error = "no")),
               "cran.r-project.org")
})

test_that("required package list includes app and DESCRIPTION dependencies without base packages", {
  root <- package_source_root()
  skip_if(is.null(root), "package source root not found")
  with_env(c(JBIBLIOMETRIX_RESOURCE_ROOT = root), {
    req <- required_packages()
    expect_true(all(c("shiny", "bibliometrix", "contentanalysis", "pdftools",
                      "bibliometrixData", "openalexR", "rscopus") %in% req$names))
    expect_true(all(c("shinycssloaders", "pdftools", "contentanalysis", "pubmedR", "curl") %in%
                      names(req$min_versions)))
    expect_false(any(c("R", "base", "stats", "utils", "methods") %in% req$names))
    expect_equal(anyDuplicated(req$names), 0L)
    expect_equal(req$min_versions[["pdftools"]], "3.6.0")
    expect_equal(req$min_versions[["contentanalysis"]], "1.1.0")
  })
})

test_that("version comparison and probe output parsing work", {
  expect_true(version_ge("3.6.0", "3.6.0"))
  expect_true(version_ge("4.0.0", "3.6.0"))
  expect_false(version_ge("3.5.9", "3.6.0"))
  expect_true(version_ge("1.0", ""))

  parsed <- parse_probe_output(c(
    "JBIB_R_VERSION\tR version 4.6.0 (2026-04-24)",
    "JBIB_PKG\tshiny\t1\t1.9.1\tNA",
    "JBIB_PKG\tmissingpkg\t0\t\tNA",
    "JBIB_PKG\tbibliometrix\t1\t5.4.1.9001\t1"
  ))
  expect_equal(parsed$r_version, "R version 4.6.0 (2026-04-24)")
  expect_equal(nrow(parsed$packages), 3L)
  expect_true(parsed$packages$installed[parsed$packages$name == "shiny"])
  expect_false(parsed$packages$installed[parsed$packages$name == "missingpkg"])
  expect_true(parsed$packages$custom[parsed$packages$name == "bibliometrix"])
})

test_that("real dependency probe code runs with the selected Rscript", {
  res <- run_command(
    rscript_bin(),
    c("--vanilla", "-e", probe_dependencies_code(c("stats", "utils", "definitelynotapackage", "jsonlite"))),
    timeout = 30
  )
  expect_null(res$error)
  expect_false(isTRUE(res$timeout))
  expect_equal(res$status, 0L)
  parsed <- parse_probe_output(res$stdout)
  expect_true(grepl("^R version ", parsed$r_version))
  expect_true(parsed$packages$installed[parsed$packages$name == "stats"])
  expect_true(parsed$packages$installed[parsed$packages$name == "utils"])
  expect_false(parsed$packages$installed[parsed$packages$name == "definitelynotapackage"])
})

test_that("dependency validation reports missing, outdated, and custom-package problems", {
  root <- make_fake_root()
  td <- temp_data_dir()
  on.exit(unlink(c(root, td), recursive = TRUE, force = TRUE), add = TRUE)
  fake_dir <- file.path(td, "fakebin")
  dir.create(fake_dir)
  req <- NULL
  with_env(c(JBIBLIOMETRIX_DATA_DIR = td, JBIBLIOMETRIX_RESOURCE_ROOT = root), {
    req <- required_packages()
  })

  fake_rscript <- file.path(fake_dir, "fake-Rscript")
  make_fake <- function(missing = character(), versions = list(),
                        custom_bm = "1", bm_version = "5.4.1.9001",
                        exit_code = 0L, stderr_text = "") {
    lines <- c("cat <<'JBIBEOF'", probe_output_lines(req$names, missing = missing,
                                                    versions = versions,
                                                    custom_bm = custom_bm,
                                                    bm_version = bm_version), "JBIBEOF")
    if (nzchar(stderr_text)) {
      lines <- c(paste0("echo '", stderr_text, "' 1>&2"), lines)
    }
    if (exit_code != 0L) lines <- c(lines, paste0("exit ", exit_code))
    write_fake_rscript(fake_dir, lines)
    fake_rscript
  }

  with_fake_environment({
    make_fake()
    ok <- check_dependencies(fake_rscript, lib = library_dir(), timeout = 10)
    expect_true(ok$ok)
    expect_equal(ok$r_version, "R version 4.6.0 (2026-04-24)")
    expect_length(ok$missing, 0L)
    expect_null(ok$error)

    make_fake(missing = c("shiny", "pdftools"))
    missing <- check_dependencies(fake_rscript, lib = library_dir(), timeout = 10)
    expect_false(missing$ok)
    expect_setequal(missing$missing, c("shiny", "pdftools"))
    expect_true(grepl("Missing R packages", missing$error))
    report <- format_dependency_report(missing)
    expect_true(grepl("Missing packages: shiny, pdftools", report, fixed = TRUE))
    expect_true(grepl("setup_dependencies.R", report, fixed = TRUE))

    make_fake(versions = list(pdftools = "3.0.0"))
    outdated <- check_dependencies(fake_rscript, lib = library_dir(), timeout = 10)
    expect_false(outdated$ok)
    expect_true(any(grepl("pdftools", outdated$version_problems, fixed = TRUE)))
    expect_true(grepl(">= 3.6.0", outdated$error, fixed = TRUE))

    make_fake(custom_bm = "0", bm_version = "5.4.1")
    wrong_custom <- check_dependencies(fake_rscript, lib = library_dir(), timeout = 10)
    expect_false(wrong_custom$ok)
    expect_true(grepl("not the customized Ollama build", wrong_custom$custom_problem))

    make_fake(custom_bm = "1", bm_version = "5.4.1")
    wrong_version <- check_dependencies(fake_rscript, lib = library_dir(), timeout = 10)
    expect_false(wrong_version$ok)
    expect_true(grepl("does not match the pinned source version", wrong_version$custom_problem))

    make_fake(missing = "bibliometrix")
    no_custom <- check_dependencies(fake_rscript, lib = library_dir(), timeout = 10)
    expect_false(no_custom$ok)
    expect_true("bibliometrix" %in% no_custom$missing)
    expect_true(grepl("customized bibliometrix package is not installed", no_custom$custom_problem))

    make_fake(exit_code = 1L, stderr_text = "probe exploded")
    failed <- check_dependencies(fake_rscript, lib = library_dir(), timeout = 10)
    expect_false(failed$ok)
    expect_true(grepl("Dependency probe failed", failed$error))
  }, data_dir = td, root = root)
})

test_that("dependency setup command quotes executable and paths", {
  root <- package_source_root()
  skip_if(is.null(root), "package source root not found")
  with_env(c(JBIBLIOMETRIX_RESOURCE_ROOT = root), {
    cmd <- dependency_setup_command("/some path/Rscript", "/some library")
    expect_true(grepl("setup_dependencies.R", cmd, fixed = TRUE))
    expect_true(grepl("--library=", cmd, fixed = TRUE))
    expect_true(grepl("--source=", cmd, fixed = TRUE))
    expect_true(grepl("some path/Rscript", cmd, fixed = TRUE))
  })
})

test_that("standalone child environment strips jamovi R runtime variables", {
  with_env(c(
    R_HOME = "/Applications/jamovi.app/Contents/Frameworks/R.framework/Resources",
    R_LIBS = "/Applications/jamovi.app/Contents/Resources/modules/base/R",
    R_LIBS_USER = "/tmp/jamovi-user-lib",
    R_PROFILE_USER = "/tmp/jamovi-profile.R",
    R_ENVIRON_USER = "/tmp/jamovi-environ",
    JAMOVI_MODULES_PATH = "/Applications/jamovi.app/Contents/Resources/modules",
    JBIB_PRESERVE_ME = "kept"
  ), {
    env <- standalone_child_env(c(
      JBIBLIOMETRIX_LIBRARY = "/tmp/jbib-lib",
      R_LIBS = "/tmp/jbib-lib"
    ))
    expect_false(any(c("R_HOME", "R_LIBS_USER", "R_PROFILE_USER",
                       "R_ENVIRON_USER", "JAMOVI_MODULES_PATH") %in% names(env)))
    expect_equal(unname(env[["R_LIBS"]]), "/tmp/jbib-lib")
    expect_equal(unname(env[["JBIBLIOMETRIX_LIBRARY"]]), "/tmp/jbib-lib")
    expect_equal(unname(env[["JBIB_PRESERVE_ME"]]), "kept")
    expect_true("PATH" %in% names(env))
  })
})

test_that("dependency probe runs without inherited jamovi R_LIBS or R_HOME", {
  td <- temp_data_dir()
  root <- make_fake_root()
  on.exit(unlink(c(td, root), recursive = TRUE, force = TRUE), add = TRUE)
  fake_dir <- file.path(td, "fakebin")
  dir.create(fake_dir)
  env_log <- file.path(td, "probe-env.txt")
  req <- NULL
  with_env(c(JBIBLIOMETRIX_DATA_DIR = td, JBIBLIOMETRIX_RESOURCE_ROOT = root), {
    req <- required_packages()
  })
  lines <- c(
    paste0("printf '%s\\n' \"${R_LIBS:-}\" \"${R_HOME:-}\" \"${JAMOVI_MODULES_PATH:-}\" > '",
           env_log, "'"),
    "case \"${R_LIBS:-} ${R_HOME:-} ${JAMOVI_MODULES_PATH:-}\" in",
    "  *jamovi*) echo 'inherited jamovi R environment' >&2; exit 9 ;;",
    "esac",
    "cat <<'JBIBEOF'",
    probe_output_lines(req$names, custom_bm = "1", bm_version = "5.4.1.9001"),
    "JBIBEOF"
  )
  fake_rscript <- write_fake_rscript(fake_dir, lines)

  with_env(c(
    JBIBLIOMETRIX_DATA_DIR = td,
    JBIBLIOMETRIX_RESOURCE_ROOT = root,
    R_HOME = "/Applications/jamovi.app/Contents/Frameworks/R.framework/Resources",
    R_LIBS = "/Applications/jamovi.app/Contents/Resources/modules/base/R",
    JAMOVI_MODULES_PATH = "/Applications/jamovi.app/Contents/Resources/modules"
  ), {
    res <- check_dependencies(fake_rscript, lib = library_dir(), timeout = 10)
    expect_true(res$ok, info = res$error %||% "")
    expect_true(grepl("Dependency probe failed", res$error %||% "") == FALSE)
  })
  logged <- readLines(env_log, warn = FALSE)
  expect_length(logged, 3L)
  expect_equal(logged[1], path.expand(file.path(td, "R-library")))
  expect_equal(logged[2], "")
  expect_equal(logged[3], "")
})
