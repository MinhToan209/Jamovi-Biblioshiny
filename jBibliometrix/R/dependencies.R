# Runtime detection, dependency preflight, Ollama checks, and HTTP readiness.

# Packages directly listed by the Shiny app's libraries.R.
APP_REQUIRED_PACKAGES <- c(
  "httr2", "base64enc", "bibliometrix", "zip", "shiny", "igraph",
  "stringr", "contentanalysis", "ggplot2", "wordcloud2", "ggmap", "maps",
  "pdftools", "tidytext", "visNetwork", "plotly", "fontawesome",
  "shinydashboardPlus", "shinydashboard", "shinyjs", "curl", "RCurl",
  "openxlsx", "shinyWidgets", "chromote", "pagedown", "Matrix",
  "dimensionsR", "pubmedR", "dplyr", "tidyr", "sparkline", "tidygraph",
  "ggraph", "future", "promises"
)

BASE_PACKAGES <- c(
  "R", "base", "compiler", "datasets", "graphics", "grDevices", "grid",
  "methods", "parallel", "splines", "stats", "stats4", "tcltk", "tools",
  "utils"
)

# Minimum versions enforced by the bundled app or bibliometrix DESCRIPTION.
APP_MIN_VERSIONS <- c(
  pdftools = "3.6.0",
  curl = "6.3.0",
  contentanalysis = "1.1.0",
  shinycssloaders = "1.1.0",
  pubmedR = "1.0.1"
)

version_ge <- function(installed, minimum) {
  if (is.null(minimum) || is.na(minimum) || !nzchar(minimum)) return(TRUE)
  if (is.na(installed) || !nzchar(installed)) return(FALSE)
  tryCatch(
    utils::compareVersion(as.character(installed), as.character(minimum)) >= 0L,
    error = function(e) FALSE
  )
}

parse_dep_field <- function(field) {
  if (is.null(field) || is.na(field) || !nzchar(field)) {
    return(list(names = character(), versions = character()))
  }
  entries <- trimws(unlist(strsplit(field, ",", fixed = TRUE)))
  entries <- entries[nzchar(entries)]
  out_names <- character()
  out_versions <- character()
  for (entry in entries) {
    m <- regexec("^([A-Za-z][A-Za-z0-9.]*)(?:[[:space:]]*\\(([^)]*)\\))?", entry)
    parts <- regmatches(entry, m)[[1]]
    if (length(parts) < 2L) next
    name <- parts[2]
    out_names <- c(out_names, name)
    min_version <- ""
    if (length(parts) >= 3L && nzchar(parts[3])) {
      vm <- regexec(">=[[:space:]]*([0-9][0-9A-Za-z.-]*)", parts[3])
      vparts <- regmatches(parts[3], vm)[[1]]
      if (length(vparts) >= 2L) min_version <- vparts[2]
    }
    out_versions <- c(out_versions, min_version)
  }
  list(names = out_names, versions = setNames(out_versions, out_names))
}

required_packages <- function() {
  names_vec <- APP_REQUIRED_PACKAGES
  versions <- APP_MIN_VERSIONS
  desc_path <- file.path(source_package_dir(), "DESCRIPTION")
  if (file.exists(desc_path)) {
    desc <- tryCatch(read.dcf(desc_path), error = function(e) NULL)
    if (!is.null(desc)) {
      fields <- intersect(c("Depends", "Imports"), colnames(desc))
      for (field in fields) {
        parsed <- parse_dep_field(desc[1, field])
        names_vec <- c(names_vec, parsed$names)
        for (nm in names(parsed$versions)) {
          v <- parsed$versions[[nm]]
          if (nzchar(v) && (!nm %in% names(versions) ||
                            utils::compareVersion(v, versions[[nm]]) > 0L)) {
            versions[[nm]] <- v
          }
        }
      }
    }
  }
  names_vec <- unique(names_vec[!names_vec %in% BASE_PACKAGES])
  versions <- versions[names(versions) %in% names_vec]
  versions <- versions[order(match(names(versions), names_vec))]
  list(names = names_vec, min_versions = versions)
}

# -- External command helpers -------------------------------------------------

run_command <- function(command, args = character(), timeout = 10, env = NULL, wd = NULL) {
  result <- tryCatch(
    processx::run(
      command = command,
      args = args,
      timeout = timeout,
      error_on_status = FALSE,
      env = env,
      wd = wd
    ),
    error = function(e) structure(list(error = conditionMessage(e)), class = "jbib_run_error")
  )
  if (inherits(result, "jbib_run_error")) {
    return(list(status = NA_integer_, stdout = "", stderr = result$error,
                timeout = FALSE, error = result$error))
  }
  list(
    status = result$status,
    stdout = result$stdout %||% "",
    stderr = result$stderr %||% "",
    timeout = isTRUE(result$timeout),
    error = NULL
  )
}

# jamovi runs module R code with its bundled R runtime, and sets R_HOME/R_LIBS
# so the module R session sees jamovi's private libraries. Standalone child
# Rscript processes must not inherit those variables: jamovi's base library
# can contain older packages (for example curl 6.2.3) that shadow the selected
# standalone R runtime, and compiled packages from a different R minor version
# must never leak into it. Build an explicit clean environment for every child.
standalone_child_env <- function(extra = NULL) {
  env <- Sys.getenv()
  drop <- c(
    "R_HOME", "R_LIBS", "R_LIBS_SITE", "R_LIBS_USER",
    "R_ENVIRON", "R_ENVIRON_USER", "R_PROFILE", "R_PROFILE_USER",
    "R_SHARE_DIR", "R_INCLUDE_DIR", "R_DOC_DIR",
    "DYLD_LIBRARY_PATH", "DYLD_FALLBACK_LIBRARY_PATH",
    "DYLD_INSERT_LIBRARIES", "DYLD_FRAMEWORK_PATH",
    "FONTCONFIG_PATH", "PANDOCHOME", "PYTHONHOME", "PYTHONPATH"
  )
  keep <- !names(env) %in% drop & !grepl("^JAMOVI_", names(env))
  env <- env[keep]
  if (!is.null(extra) && length(extra)) {
    if (is.null(names(extra)) || any(!nzchar(names(extra)))) {
      stop("Child environment overrides must be named.", call. = FALSE)
    }
    for (nm in names(extra)) env[[nm]] <- as.character(extra[[nm]])[1]
  }
  env
}

# -- Rscript detection --------------------------------------------------------

validate_rscript <- function(path, timeout = 5) {
  path <- trim_scalar(path)
  if (!nzchar(path)) {
    return(list(ok = FALSE, path = path, version = "", error = "Rscript path is empty."))
  }
  expanded <- path.expand(path)
  if (!file.exists(expanded)) {
    return(list(ok = FALSE, path = expanded, version = "",
                error = paste0("File does not exist: ", expanded)))
  }
  if (dir.exists(expanded)) {
    return(list(ok = FALSE, path = expanded, version = "",
                error = paste0("Path is a directory, not an executable: ", expanded)))
  }
  res <- run_command(expanded, "--version", timeout = timeout)
  if (isTRUE(res$timeout)) {
    return(list(ok = FALSE, path = expanded, version = "",
                error = paste0("Timed out while running '", expanded, " --version'.")))
  }
  if (!is.null(res$error) || is.na(res$status) || res$status != 0L) {
    detail <- trim_scalar(paste(c(res$stderr, res$stdout), collapse = " "))
    return(list(ok = FALSE, path = expanded, version = "",
                error = paste0("'", expanded, " --version' failed",
                               if (nzchar(detail)) paste0(": ", detail) else ".")))
  }
  output <- paste(c(res$stdout, res$stderr), collapse = "\n")
  if (!grepl("Rscript|R version|version[[:space:]]+[0-9]+\\.[0-9]+", output, ignore.case = TRUE)) {
    return(list(ok = FALSE, path = expanded, version = "",
                error = paste0("'", expanded, " --version' did not look like Rscript output.")))
  }
  lines <- trimws(strsplit(output, "\n", fixed = TRUE)[[1]])
  lines <- lines[nzchar(lines)]
  version <- if (length(lines)) lines[1] else ""
  norm <- tryCatch(normalizePath(expanded, winslash = "/", mustWork = FALSE), error = function(e) expanded)
  list(ok = TRUE, path = norm, version = version, error = NULL)
}

find_in_path <- function(name = "Rscript", path = Sys.getenv("PATH"),
                         platform = Sys.info()[["sysname"]]) {
  if (!nzchar(path)) return(character())
  sep <- if (identical(platform, "Windows")) ";" else ":"
  dirs <- strsplit(path, sep, fixed = TRUE)[[1]]
  dirs <- gsub('^"|"$', "", trimws(dirs))
  dirs <- dirs[nzchar(dirs)]
  names_to_try <- if (identical(platform, "Windows")) c(paste0(name, ".exe"), name) else name
  found <- character()
  for (dir in dirs) {
    for (nm in names_to_try) {
      candidate <- file.path(dir, nm)
      if (file.exists(candidate) && !dir.exists(candidate)) {
        found <- c(found, candidate)
      }
    }
  }
  unique(found)
}

standard_rscript_candidates <- function(platform = Sys.info()[["sysname"]]) {
  if (identical(platform, "Darwin")) {
    return(c(
      "/usr/local/bin/Rscript",
      "/opt/homebrew/bin/Rscript",
      "/Library/Frameworks/R.framework/Resources/bin/Rscript"
    ))
  }
  if (identical(platform, "Windows")) {
    roots <- unique(c(
      Sys.getenv("ProgramFiles", "C:/Program Files"),
      Sys.getenv("ProgramFiles(x86)", ""),
      Sys.getenv("LOCALAPPDATA", ""),
      "C:/R"
    ))
    roots <- gsub("\\\\", "/", roots[nzchar(roots)])
    out <- character()
    for (root in roots) {
      patterns <- c(
        file.path(root, "R", "R-*", "bin", "Rscript.exe"),
        file.path(root, "R", "R-*", "bin", "x64", "Rscript.exe"),
        file.path(root, "Programs", "R", "R-*", "bin", "Rscript.exe"),
        file.path(root, "R-*", "bin", "Rscript.exe")
      )
      for (pattern in patterns) {
        hits <- Sys.glob(pattern)
        if (length(hits)) out <- c(out, hits)
      }
    }
    out <- sort(unique(out), decreasing = TRUE)
    return(out)
  }
  c(
    "/usr/bin/Rscript",
    "/usr/local/bin/Rscript",
    "/usr/lib/R/bin/Rscript",
    sort(Sys.glob("/opt/R/*/bin/Rscript"), decreasing = TRUE)
  )
}

detect_rscript <- function(explicit = "", path = Sys.getenv("PATH"),
                           platform = Sys.info()[["sysname"]],
                           standard_candidates = NULL,
                           validator = validate_rscript) {
  explicit <- trim_scalar(explicit)
  if (nzchar(explicit)) {
    check <- validator(path.expand(explicit))
    if (!isTRUE(check$ok)) {
      stop(
        "The configured Rscript override is not usable: ", check$error,
        " Fix or clear the 'Rscript path' option in jBibliometrix.",
        call. = FALSE
      )
    }
    return(list(path = check$path, version = check$version, source = "override"))
  }

  path_candidates <- find_in_path("Rscript", path = path, platform = platform)
  if (is.null(standard_candidates)) {
    standard_candidates <- standard_rscript_candidates(platform = platform)
  }
  seen <- character()
  candidates <- character()
  for (candidate in c(path_candidates, standard_candidates)) {
    if (!nzchar(candidate)) next
    key <- tryCatch(normalizePath(candidate, winslash = "/", mustWork = FALSE),
                    error = function(e) candidate)
    if (!key %in% seen) {
      seen <- c(seen, key)
      candidates <- c(candidates, candidate)
    }
  }

  rejected <- character()
  for (candidate in candidates) {
    if (!file.exists(candidate) || dir.exists(candidate)) next
    check <- validator(candidate)
    if (isTRUE(check$ok)) {
      source <- if (candidate %in% path_candidates) "PATH" else "standard"
      return(list(path = check$path, version = check$version, source = source,
                  rejected = rejected))
    }
    rejected <- c(rejected, paste0(candidate, ": ", check$error))
  }

  msg <- paste0(
    "No usable standalone Rscript executable was found. Install a standard ",
    "R installation (including Rscript) from https://cran.r-project.org/ ",
    "and make sure Rscript is on PATH, or set the 'Rscript path' option in ",
    "jBibliometrix to the full path of Rscript."
  )
  if (length(rejected)) {
    msg <- paste0(msg, " Rejected candidates: ", paste(rejected, collapse = "; "))
  }
  stop(msg, call. = FALSE)
}

# -- Dependency preflight -----------------------------------------------------

probe_dependencies_code <- function(package_names = required_packages()$names) {
  pkg_literal <- paste(deparse(package_names), collapse = " ")
  paste(
    'lib <- Sys.getenv("JBIBLIOMETRIX_LIBRARY", "")',
    'paths <- .libPaths()',
    'paths <- vapply(paths, normalizePath, character(1), winslash = "/", mustWork = FALSE)',
    'paths <- paths[!grepl("(^|/)modules/base/R/?$", paths)]',
    'if (nzchar(lib) && dir.exists(lib)) paths <- c(lib, paths)',
    '.libPaths(unique(paths))',
    'cat("JBIB_R_VERSION\\t", R.version.string, "\\n", sep = "")',
    sprintf("for (pkg in %s) {", pkg_literal),
    '  found <- tryCatch(find.package(pkg, quiet = TRUE), error = function(e) character())',
    '  installed <- length(found) > 0',
    '  ver <- if (installed) as.character(tryCatch(utils::packageVersion(pkg), error = function(e) "")) else ""',
    '  custom <- if (pkg == "bibliometrix" && installed) {',
    '    app <- file.path(found[1], "biblioshiny", "biblioAI.R")',
    '    ok <- nzchar(app) && file.exists(app) && any(grepl("ollama_ai <- function", readLines(app, warn = FALSE), fixed = TRUE))',
    '    as.integer(ok)',
    '  } else NA_integer_',
    '  cat("JBIB_PKG\\t", pkg, "\\t", as.integer(installed), "\\t", ver, "\\t", custom, "\\n", sep = "")',
    '}',
    sep = "\n"
  )
}

parse_probe_output <- function(output) {
  output <- paste(output, collapse = "\n")
  lines <- strsplit(output, "\n", fixed = TRUE)[[1]]
  r_version <- ""
  rows <- list()
  for (line in lines) {
    if (startsWith(line, "JBIB_R_VERSION\t")) {
      r_version <- trim_scalar(sub("^JBIB_R_VERSION\t", "", line))
    } else if (startsWith(line, "JBIB_PKG\t")) {
      parts <- strsplit(line, "\t", fixed = TRUE)[[1]]
      if (length(parts) >= 5L) {
        custom_txt <- trim_scalar(parts[5])
        custom <- if (identical(custom_txt, "1")) TRUE else if (identical(custom_txt, "0")) FALSE else NA
        rows[[length(rows) + 1L]] <- data.frame(
          name = parts[2],
          installed = identical(parts[3], "1"),
          version = trim_scalar(parts[4]),
          custom = custom,
          stringsAsFactors = FALSE
        )
      }
    }
  }
  list(r_version = r_version,
       packages = if (length(rows)) do.call(rbind, rows) else data.frame())
}

check_dependencies <- function(rscript, lib = library_dir(), timeout = 30) {
  req <- required_packages()
  lib <- path.expand(lib)
  code <- probe_dependencies_code(req$names)
  env <- standalone_child_env(c(
    JBIBLIOMETRIX_LIBRARY = lib,
    R_LIBS = lib
  ))
  res <- run_command(rscript, c("--vanilla", "-e", code), timeout = timeout, env = env)
  if (!is.null(res$error) || isTRUE(res$timeout) || is.na(res$status) || res$status != 0L) {
    detail <- trim_scalar(paste(c(res$stderr, res$stdout), collapse = " "))
    if (isTRUE(res$timeout)) detail <- "Dependency probe timed out."
    if (!nzchar(detail)) detail <- res$error %||% "Dependency probe failed."
    msg <- paste0("Dependency probe failed: ", detail)
    return(list(
      ok = FALSE, rscript = rscript, library = lib, r_version = "",
      packages = data.frame(), missing = req$names, version_problems = character(),
      custom_problem = "Dependency probe could not run.",
      issues = msg,
      error = msg
    ))
  }
  parsed <- parse_probe_output(res$stdout)
  pkgs <- parsed$packages
  if (!nrow(pkgs)) {
    return(list(
      ok = FALSE, rscript = rscript, library = lib, r_version = parsed$r_version,
      packages = pkgs, missing = req$names, version_problems = character(),
      custom_problem = "Dependency probe returned no package data.",
      issues = "Dependency probe returned no package data.",
      error = "Dependency probe returned no package data."
    ))
  }
  min_versions <- req$min_versions
  pkgs$min_version <- vapply(pkgs$name, function(nm) {
    if (nm %in% names(min_versions)) unname(min_versions[[nm]]) else ""
  }, character(1))
  pkgs$version_ok <- mapply(
    function(installed, version, minimum) {
      if (!isTRUE(installed)) return(FALSE)
      version_ge(version, minimum)
    },
    pkgs$installed, pkgs$version, pkgs$min_version,
    SIMPLIFY = TRUE, USE.NAMES = FALSE
  )
  missing <- pkgs$name[!pkgs$installed]
  version_problems <- character()
  for (i in seq_len(nrow(pkgs))) {
    if (isTRUE(pkgs$installed[i]) && !isTRUE(pkgs$version_ok[i])) {
      version_problems <- c(
        version_problems,
        paste0(pkgs$name[i], " needs >= ", pkgs$min_version[i],
               " (found ", pkgs$version[i], ")")
      )
    }
  }
  source_ver <- source_version()
  bm <- pkgs[pkgs$name == "bibliometrix", , drop = FALSE]
  custom_problem <- NULL
  if (!nrow(bm) || !isTRUE(bm$installed[1])) {
    custom_problem <- "The customized bibliometrix package is not installed."
  } else {
    if (!isTRUE(bm$custom[1])) {
      custom_problem <- paste0(
        "The installed bibliometrix package is not the customized Ollama build ",
        "(expected from inst/biblioshiny_ollama)."
      )
    } else if (!identical(source_ver, "unknown") && !identical(bm$version[1], source_ver)) {
      custom_problem <- paste0(
        "Installed customized bibliometrix version ", bm$version[1],
        " does not match the pinned source version ", source_ver, "."
      )
    }
  }
  issues <- character()
  if (length(missing)) {
    issues <- c(issues, paste0("Missing R packages: ", paste(missing, collapse = ", ")))
  }
  if (length(version_problems)) {
    issues <- c(issues, paste0("Incompatible R package versions: ",
                               paste(version_problems, collapse = "; ")))
  }
  if (!is.null(custom_problem)) issues <- c(issues, custom_problem)
  list(
    ok = length(issues) == 0L,
    rscript = rscript,
    library = lib,
    r_version = parsed$r_version,
    packages = pkgs,
    missing = missing,
    version_problems = version_problems,
    custom_problem = if (is.null(custom_problem)) NULL else custom_problem,
    issues = issues,
    error = if (length(issues)) paste(issues, collapse = " ") else NULL
  )
}

quote_for_display <- function(x) {
  if (identical(Sys.info()[["sysname"]], "Windows")) {
    paste0('"', gsub('"', '\\"', x, fixed = TRUE), '"')
  } else {
    shQuote(x)
  }
}

dependency_setup_command <- function(rscript = NULL, lib = library_dir()) {
  script <- tryCatch(script_path("setup_dependencies.R"), error = function(e) "setup_dependencies.R")
  rs <- if (is.null(rscript) || !nzchar(rscript)) "Rscript" else rscript
  paste(
    quote_for_display(rs),
    quote_for_display(script),
    paste0("--library=", quote_for_display(path.expand(lib))),
    paste0("--source=", quote_for_display(source_package_dir()))
  )
}

# Run the dedicated-library setup script with the selected standalone Rscript.
# This is invoked automatically when preflight finds missing/outdated packages
# or a non-customized bibliometrix build. Arguments are passed as an argv
# vector (never concatenated into a shell command).
run_dependency_setup <- function(rscript, lib = library_dir(create = TRUE),
                                 timeout = 900, force = FALSE) {
  script <- tryCatch(script_path("setup_dependencies.R"),
                     error = function(e) e)
  if (inherits(script, "error")) {
    return(list(ok = FALSE, attempted = FALSE, status = NA_integer_,
                timeout = FALSE, output = "",
                error = conditionMessage(script)))
  }
  source_dir <- tryCatch(source_package_dir(), error = function(e) e)
  if (inherits(source_dir, "error")) {
    return(list(ok = FALSE, attempted = FALSE, status = NA_integer_,
                timeout = FALSE, output = "",
                error = conditionMessage(source_dir)))
  }
  lib_expanded <- path.expand(lib)
  args <- c("--vanilla", script,
            paste0("--library=", lib_expanded),
            paste0("--source=", source_dir))
  if (isTRUE(force)) args <- c(args, "--force")
  res <- run_command(
    rscript,
    args,
    timeout = timeout,
    env = standalone_child_env(c(
      JBIBLIOMETRIX_DATA_DIR = data_dir(create = FALSE),
      R_LIBS = lib_expanded
    ))
  )
  output <- trim_scalar(paste(c(res$stdout, res$stderr), collapse = "\n"))
  if (nchar(output) > 4000L) {
    output <- paste0("...", substring(output, nchar(output) - 3999L))
  }
  ok <- is.null(res$error) && !isTRUE(res$timeout) &&
    !is.na(res$status) && identical(as.integer(res$status), 0L)
  error <- NULL
  if (!ok) {
    error <- if (isTRUE(res$timeout)) {
      paste0("Dependency setup timed out after ", timeout, " seconds.")
    } else if (!is.null(res$error) && nzchar(res$error)) {
      res$error
    } else {
      paste0("Dependency setup exited with status ", res$status, ".")
    }
  }
  list(
    ok = ok,
    attempted = TRUE,
    status = res$status,
    timeout = isTRUE(res$timeout),
    output = output,
    error = error
  )
}

format_dependency_report <- function(result, rscript = result$rscript) {
  if (is.null(result)) return("Dependency check has not been run.")
  lines <- c()
  if (!is.null(result$r_version) && nzchar(result$r_version)) {
    lines <- c(lines, paste0("R runtime: ", result$r_version))
  }
  if (!is.null(result$library)) lines <- c(lines, paste0("Dedicated library: ", result$library))
  if (!is.null(result$rscript)) lines <- c(lines, paste0("Rscript: ", result$rscript))
  if (length(result$missing)) {
    lines <- c(lines, paste0("Missing packages: ", paste(result$missing, collapse = ", ")))
  }
  if (length(result$version_problems)) {
    lines <- c(lines, paste0("Version issue: ", paste(result$version_problems, collapse = "; ")))
  }
  if (!is.null(result$custom_problem)) {
    lines <- c(lines, result$custom_problem)
  }
  if (isTRUE(result$ok)) {
    lines <- c(lines, "All required packages and the customized bibliometrix build were found.")
  } else {
    lines <- c(lines, "", "Install/repair the dedicated dependency library with:",
               dependency_setup_command(rscript, result$library))
    lines <- c(lines, "", "The standalone Rscript must have a working internet connection for missing CRAN packages (or a configured package repository). The customized package itself is always installed from the pinned local source.")
  }
  paste(lines, collapse = "\n")
}

# -- HTTP helpers -------------------------------------------------------------

raw_to_text <- function(raw) {
  if (!length(raw)) return("")
  raw <- raw[raw != as.raw(0)]
  txt <- tryCatch(rawToChar(raw), error = function(e) "")
  tryCatch(iconv(txt, from = "", to = "UTF-8", sub = "?"), error = function(e) txt)
}

http_get_fallback <- function(url, timeout = 2) {
  old <- getOption("timeout")
  on.exit(options(timeout = old), add = TRUE)
  options(timeout = max(1, ceiling(timeout)))
  body <- tryCatch({
    con <- url(url, open = "rb")
    on.exit(close(con), add = TRUE)
    paste(readLines(con, warn = FALSE), collapse = "\n")
  }, error = function(e) structure(list(error = conditionMessage(e)), class = "jbib_http_error"))
  if (inherits(body, "jbib_http_error")) {
    return(list(ok = FALSE, status = NA_integer_, body = "", error = body$error))
  }
  list(ok = TRUE, status = 200L, body = body, error = NULL)
}

http_get <- function(url, timeout = 2, connect_timeout = 1) {
  if (!requireNamespace("curl", quietly = TRUE)) {
    return(http_get_fallback(url, timeout = timeout))
  }
  handle <- tryCatch(
    curl::new_handle(
      timeout = as.numeric(timeout),
      connecttimeout = as.numeric(connect_timeout),
      failonerror = FALSE,
      followlocation = TRUE,
      useragent = "jBibliometrix/1.0.0"
    ),
    error = function(e) NULL
  )
  if (is.null(handle)) return(http_get_fallback(url, timeout = timeout))
  res <- tryCatch(curl::curl_fetch_memory(url, handle = handle), error = function(e) e)
  if (inherits(res, "error")) {
    return(list(ok = FALSE, status = NA_integer_, body = "",
                error = conditionMessage(res)))
  }
  status <- as.integer(res$status_code)
  list(
    ok = !is.na(status) && status >= 200L && status < 400L,
    status = status,
    body = raw_to_text(res$content),
    error = NULL
  )
}

http_ready <- function(url, timeout = 1) {
  res <- http_get(url, timeout = max(0.2, timeout), connect_timeout = max(0.1, min(1, timeout)))
  list(ok = isTRUE(res$ok), status = res$status, error = res$error)
}

wait_for_ready <- function(url, timeout = 180, poll_interval = 0.25,
                           probe = http_ready, process_alive = NULL) {
  start <- proc.time()[["elapsed"]]
  deadline <- start + timeout
  last <- list(ok = FALSE, status = NA_integer_, error = "Not checked")
  repeat {
    now <- proc.time()[["elapsed"]]
    remaining <- deadline - now
    # Connection-refused probes return immediately and are retried. Once the
    # server accepts the connection, give the single HTTP request the rest of
    # the startup budget: Biblioshiny's first Shiny UI render can take tens of
    # seconds, and aborting/retrying short HTTP GETs piles up expensive renders
    # in the single-threaded Shiny server.
    probe_timeout <- max(0.15, if (remaining > 0) remaining else 0.25)
    last <- tryCatch(
      probe(url, timeout = probe_timeout),
      error = function(e) list(ok = FALSE, status = NA_integer_,
                               error = conditionMessage(e))
    )
    if (isTRUE(last$ok)) {
      return(list(ready = TRUE, reason = "ready", elapsed = now - start,
                  status = last$status, error = NULL))
    }
    if (!is.null(process_alive) && !isTRUE(process_alive())) {
      return(list(ready = FALSE, reason = "process_exited",
                  elapsed = proc.time()[["elapsed"]] - start,
                  status = last$status, error = last$error))
    }
    now <- proc.time()[["elapsed"]]
    if (now >= deadline) {
      return(list(ready = FALSE, reason = "timeout", elapsed = now - start,
                  status = last$status, error = last$error))
    }
    Sys.sleep(min(max(0.01, poll_interval), max(0, deadline - now)))
  }
}

port_is_in_use <- function(host, port, timeout = 0.5) {
  target_host <- browser_host(host)
  con <- tryCatch(
    suppressWarnings(socketConnection(
      host = target_host, port = as.integer(port), open = "r+",
      blocking = TRUE, timeout = max(0.1, timeout)
    )),
    error = function(e) NULL
  )
  if (is.null(con)) return(FALSE)
  try(close(con), silent = TRUE)
  TRUE
}
