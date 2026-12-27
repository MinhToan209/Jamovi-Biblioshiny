#!/usr/bin/env Rscript
# Install the standalone Biblioshiny dependency set into jBibliometrix's own
# user-writable library, then install the pinned customized bibliometrix source
# package there. No administrator privileges and no writes to jamovi's private
# R library. Offline mode works when the required packages are already present.

`%||%` <- function(x, y) if (is.null(x) || !length(x)) y else x

parse_setup_args <- function(args) {
  out <- list(offline = FALSE, `skip-cran` = FALSE, force = FALSE)
  for (arg in args) {
    if (identical(arg, "--offline")) {
      out$offline <- TRUE
    } else if (identical(arg, "--skip-cran")) {
      out[["skip-cran"]] <- TRUE
    } else if (identical(arg, "--force")) {
      out$force <- TRUE
    } else if (grepl("^--(library|source|repos)=", arg)) {
      key <- sub("^--([^=]+)=.*$", "\\1", arg)
      out[[key]] <- sub("^--[^=]+=", "", arg)
    } else if (arg %in% c("-h", "--help")) {
      cat("Usage: setup_dependencies.R [--library=PATH] [--source=PATH] ",
          "[--repos=URL] [--offline] [--skip-cran] [--force]\n", sep = "")
      quit(save = "no", status = 0L)
    } else {
      stop("Unknown argument: ", arg, call. = FALSE)
    }
  }
  out
}

setup_fail <- function(...) {
  message("jBibliometrix setup failed: ", paste0(..., collapse = ""))
  quit(save = "no", status = 1L)
}

# Keep in sync with APP_REQUIRED_PACKAGES / APP_MIN_VERSIONS in R/dependencies.R
APP_PACKAGES <- c(
  "httr2", "base64enc", "bibliometrix", "zip", "shiny", "igraph",
  "stringr", "contentanalysis", "ggplot2", "wordcloud2", "ggmap", "maps",
  "pdftools", "tidytext", "visNetwork", "plotly", "fontawesome",
  "shinydashboardPlus", "shinydashboard", "shinyjs", "curl", "RCurl",
  "openxlsx", "shinyWidgets", "chromote", "pagedown", "Matrix",
  "dimensionsR", "pubmedR", "dplyr", "tidyr", "sparkline", "tidygraph",
  "ggraph", "future", "promises"
)
APP_MIN_VERSIONS <- c(
  pdftools = "3.6.0",
  curl = "6.3.0",
  contentanalysis = "1.1.0",
  shinycssloaders = "1.1.0",
  pubmedR = "1.0.1"
)
BASE_PACKAGES <- c(
  "R", "base", "compiler", "datasets", "graphics", "grDevices", "grid",
  "methods", "parallel", "splines", "stats", "stats4", "tcltk", "tools",
  "utils"
)

args <- tryCatch(parse_setup_args(commandArgs(trailingOnly = TRUE)),
                 error = function(e) e)
if (inherits(args, "error")) setup_fail(conditionMessage(args))

script_arg <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
script_file <- if (length(script_arg)) {
  normalizePath(sub("^--file=", "", script_arg[1]), winslash = "/", mustWork = FALSE)
} else {
  normalizePath("setup_dependencies.R", winslash = "/", mustWork = FALSE)
}
script_dir <- dirname(script_file)

data_dir <- Sys.getenv("JBIBLIOMETRIX_DATA_DIR", "")
if (!nzchar(data_dir)) data_dir <- tools::R_user_dir("jBibliometrix", "data")
data_dir <- path.expand(data_dir)
lib <- path.expand(trimws(args[["library"]] %||% file.path(data_dir, "R-library")))
source_dir <- path.expand(trimws(args[["source"]] %||%
                                   file.path(script_dir, "..", "biblioshiny_ollama")))
source_dir <- normalizePath(source_dir, winslash = "/", mustWork = FALSE)
repos_arg <- trimws(args[["repos"]] %||% Sys.getenv("JBIBLIOMETRIX_CRAN_REPO", ""))
if (!nzchar(repos_arg)) repos_arg <- "https://cloud.r-project.org"
repos <- trimws(unlist(strsplit(repos_arg, ",", fixed = TRUE)))
repos <- repos[nzchar(repos)]
offline <- isTRUE(args$offline) || identical(Sys.getenv("JBIBLIOMETRIX_OFFLINE", ""), "1")
skip_cran <- isTRUE(args[["skip-cran"]])
force_install <- isTRUE(args$force)

if (offline && !skip_cran) {
  cat("Setup mode: offline (missing packages cannot be downloaded).\n")
}
if (!dir.exists(source_dir) || !file.exists(file.path(source_dir, "DESCRIPTION"))) {
  setup_fail(
    "Pinned biblioshiny_ollama source package not found at: ", source_dir,
    ". Pass --source=/path/to/inst/biblioshiny_ollama or keep the module intact."
  )
}
desc <- tryCatch(read.dcf(file.path(source_dir, "DESCRIPTION")),
                 error = function(e) NULL)
if (is.null(desc) || !"Package" %in% colnames(desc) ||
    !identical(trimws(as.character(desc[1, "Package"])), "bibliometrix")) {
  setup_fail("Source directory does not contain the bibliometrix R package: ", source_dir)
}
source_version <- trimws(as.character(desc[1, "Version"]))
cat("jBibliometrix dependency setup\n")
cat("R: ", R.version.string, " (", R.home(), ")\n", sep = "")
cat("Dedicated library: ", lib, "\n", sep = "")
cat("Pinned customized source: ", source_dir, " (bibliometrix ", source_version, ")\n", sep = "")
cat("No administrator privileges are required; jamovi's R library is not modified.\n")

if (!dir.exists(lib)) {
  dir.create(lib, recursive = TRUE, showWarnings = FALSE)
}
if (!dir.exists(lib)) setup_fail("Could not create dedicated library: ", lib)
if (file.access(lib, 2) != 0) setup_fail("Dedicated library is not writable: ", lib)
lib <- normalizePath(lib, winslash = "/", mustWork = TRUE)
existing_libs <- .libPaths()
existing_libs <- vapply(existing_libs, normalizePath, character(1),
                        winslash = "/", mustWork = FALSE)
existing_libs <- existing_libs[!grepl("(^|/)modules/base/R/?$", existing_libs)]
.libPaths(unique(c(lib, existing_libs)))

parse_dep_field <- function(field) {
  if (is.null(field) || is.na(field) || !nzchar(field)) {
    return(list(names = character(), versions = character()))
  }
  entries <- trimws(unlist(strsplit(field, ",", fixed = TRUE)))
  entries <- entries[nzchar(entries)]
  out_names <- character()
  out_versions <- character()
  for (entry in entries) {
    parts <- regmatches(entry, regexec("^([A-Za-z][A-Za-z0-9.]*)(?:[[:space:]]*\\(([^)]*)\\))?", entry))[[1]]
    if (length(parts) < 2L) next
    out_names <- c(out_names, parts[2])
    min_version <- ""
    if (length(parts) >= 3L && nzchar(parts[3])) {
      vparts <- regmatches(parts[3], regexec(">=[[:space:]]*([0-9][0-9A-Za-z.-]*)", parts[3]))[[1]]
      if (length(vparts) >= 2L) min_version <- vparts[2]
    }
    out_versions <- c(out_versions, min_version)
  }
  list(names = out_names, versions = setNames(out_versions, out_names))
}

required_names <- APP_PACKAGES
min_versions <- APP_MIN_VERSIONS
for (field in intersect(c("Depends", "Imports"), colnames(desc))) {
  parsed <- parse_dep_field(desc[1, field])
  required_names <- c(required_names, parsed$names)
  for (nm in names(parsed$versions)) {
    v <- parsed$versions[[nm]]
    if (nzchar(v) && (!nm %in% names(min_versions) ||
                      utils::compareVersion(v, min_versions[[nm]]) > 0L)) {
      min_versions[[nm]] <- v
    }
  }
}
required_names <- unique(required_names[!required_names %in% BASE_PACKAGES])

installed_status <- function() {
  ip <- tryCatch(installed.packages(), error = function(e) matrix(character(), 0, 0))
  ok <- character()
  bad <- character()
  for (pkg in required_names) {
    if (!pkg %in% rownames(ip)) {
      bad <- c(bad, pkg)
      next
    }
    ver <- ip[pkg, "Version"]
    minv <- if (pkg %in% names(min_versions)) min_versions[[pkg]] else ""
    if (nzchar(minv) && utils::compareVersion(ver, minv) < 0L) {
      bad <- c(bad, pkg)
    } else {
      ok <- c(ok, pkg)
    }
  }
  list(ok = ok, bad = bad, ip = ip)
}

status <- installed_status()
cran_needed <- setdiff(status$bad, "bibliometrix")
if (length(cran_needed)) {
  cat("Missing or outdated packages: ", paste(cran_needed, collapse = ", "), "\n", sep = "")
  if (offline) {
    setup_fail(
      "Offline mode cannot download missing packages: ", paste(cran_needed, collapse = ", "),
      ". Connect to the internet (or point --repos at an accessible/local repository) and rerun setup_dependencies.R. ",
      "If your R already has these packages, make sure setup uses the same R runtime."
    )
  }
  if (skip_cran) {
    setup_fail("--skip-cran was specified but packages are missing/outdated: ",
               paste(cran_needed, collapse = ", "))
  }
  cat("Installing CRAN packages into ", lib, " from ",
      paste(repos, collapse = ", "), "...\n", sep = "")
  install_warnings <- character()
  install_error <- tryCatch({
    withCallingHandlers(
      utils::install.packages(
        cran_needed, lib = lib, repos = repos, dependencies = NA,
        Ncpus = max(1L, as.integer(getOption("Ncpus", 1L)))
      ),
      warning = function(w) {
        install_warnings <<- c(install_warnings, conditionMessage(w))
        invokeRestart("muffleWarning")
      }
    )
    NULL
  }, error = function(e) conditionMessage(e))
  if (!is.null(install_error)) {
    setup_fail("CRAN package installation failed: ", install_error)
  }
  status <- installed_status()
  still_bad <- setdiff(status$bad, "bibliometrix")
  if (length(still_bad)) {
    detail <- if (length(install_warnings)) {
      paste0(" Installer messages: ", paste(unique(tail(install_warnings, 8)), collapse = " | "))
    } else {
      ""
    }
    setup_fail(
      "Some required packages could not be installed: ", paste(still_bad, collapse = ", "),
      ". Check internet access/CRAN availability, a compatible R version, and system build tools. ",
      "For an offline setup, preinstall them with the same R runtime or use a local CRAN mirror via --repos.", detail
    )
  }
  cat("CRAN dependency installation complete.\n")
} else {
  cat("All required CRAN/app packages are already available to this R runtime.\n")
}

# Always prefer the pinned local customized bibliometrix package in our library.
local_pkg_dir <- file.path(lib, "bibliometrix")
custom_present <- function() {
  if (!dir.exists(local_pkg_dir) || !file.exists(file.path(local_pkg_dir, "DESCRIPTION"))) return(FALSE)
  d <- tryCatch(read.dcf(file.path(local_pkg_dir, "DESCRIPTION")), error = function(e) NULL)
  if (is.null(d) || !"Version" %in% colnames(d)) return(FALSE)
  if (!identical(trimws(as.character(d[1, "Version"])), source_version)) return(FALSE)
  ai <- file.path(local_pkg_dir, "biblioshiny", "biblioAI.R")
  if (!file.exists(ai)) return(FALSE)
  any(grepl("ollama_ai <- function", readLines(ai, warn = FALSE), fixed = TRUE))
}

if (!force_install && custom_present()) {
  cat("Customized bibliometrix ", source_version,
      " is already installed in the dedicated library.\n", sep = "")
} else {
  cat("Installing pinned customized bibliometrix from local source into ",
      lib, ". This is offline-capable once dependencies are present...\n", sep = "")
  install_warnings <- character()
  install_error <- tryCatch({
    withCallingHandlers(
      utils::install.packages(source_dir, lib = lib, repos = NULL, type = "source"),
      warning = function(w) {
        install_warnings <<- c(install_warnings, conditionMessage(w))
        invokeRestart("muffleWarning")
      }
    )
    NULL
  }, error = function(e) conditionMessage(e))
  if (!is.null(install_error)) {
    setup_fail("Could not install the customized bibliometrix source: ", install_error)
  }
  if (!custom_present()) {
    detail <- if (length(install_warnings)) {
      paste0(" Installer messages: ", paste(unique(tail(install_warnings, 8)), collapse = " | "))
    } else {
      ""
    }
    setup_fail(
      "The local bibliometrix source install did not produce a valid customized ",
      "package at ", local_pkg_dir, ". Check that all dependencies are installed ",
      "for this R version and that R can compile/install packages.", detail
    )
  }
  cat("Customized bibliometrix ", source_version, " installed successfully.\n", sep = "")
}

# Final verification with the dedicated library available.
.libPaths(c(lib, .libPaths()))
final_status <- installed_status()
remaining <- setdiff(final_status$bad, character())
if (length(remaining)) {
  setup_fail("Dependency verification failed; still missing/outdated: ",
             paste(remaining, collapse = ", "))
}
cat("\nSetup complete.\n")
cat("Library: ", lib, "\n", sep = "")
cat("Customized bibliometrix: ", source_version, "\n", sep = "")
cat("You can now use 'Open Biblioshiny' in the jBibliometrix jamovi module.\n")
