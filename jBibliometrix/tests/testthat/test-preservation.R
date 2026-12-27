test_that("pinned upstream version metadata is present in vendor and inst copies", {
  root <- package_source_root()
  skip_if(is.null(root), "package source root not found")
  vendor_version <- file.path(root, "vendor", "UPSTREAM_VERSION")
  inst_version <- file.path(root, "inst", "UPSTREAM_VERSION")
  skip_if(!file.exists(vendor_version) || !file.exists(inst_version),
          "pinned version metadata not found (installed package)")
  expect_identical(readLines(vendor_version, warn = FALSE),
                   readLines(inst_version, warn = FALSE))
  txt <- paste(readLines(inst_version, warn = FALSE), collapse = "\n")
  expect_true(grepl("Commit: 56574a42cf60dcce5a8cec848f3210b4fe73c146", txt, fixed = TRUE))
  expect_true(grepl("Version: 5.4.1.9001|PackageVersion: 5.4.1.9001", txt))
  expect_true(grepl("MinhToan209/biblioshiny_ollama", txt, fixed = TRUE))
})

test_that("vendor checkout is at the pinned upstream commit and unmodified", {
  root <- package_source_root()
  skip_if(is.null(root), "package source root not found")
  vendor <- file.path(root, "vendor", "biblioshiny_ollama")
  skip_if(!dir.exists(file.path(vendor, ".git")), "vendor git checkout unavailable")
  skip_if(!nzchar(Sys.which("git")), "git unavailable")
  expect_equal(trimws(processx::run("git", c("-C", vendor, "rev-parse", "HEAD"))$stdout),
               "56574a42cf60dcce5a8cec848f3210b4fe73c146")
  status <- processx::run("git", c("-C", vendor, "status", "--porcelain"))$stdout
  expect_equal(trimws(status), "")
})

test_that("customized Ollama source files are preserved byte-for-byte in inst except documented shim", {
  root <- package_source_root()
  skip_if(is.null(root), "package source root not found")
  vendor <- file.path(root, "vendor", "biblioshiny_ollama")
  inst <- file.path(root, "inst", "biblioshiny_ollama")
  skip_if(!dir.exists(vendor), "vendor checkout unavailable")

  excluded <- function(x) grepl("(^|/)\\.git(/|$)", x)
  vendor_files <- list.files(vendor, recursive = TRUE, all.files = TRUE,
                             no.. = TRUE, full.names = FALSE)
  vendor_files <- vendor_files[!excluded(vendor_files)]
  inst_files <- list.files(inst, recursive = TRUE, all.files = TRUE,
                           no.. = TRUE, full.names = FALSE)
  inst_files <- inst_files[!excluded(inst_files)]
  expect_setequal(vendor_files, inst_files)

  shim_rels <- file.path("inst", "biblioshiny", "libraries.R")
  compare_files <- setdiff(vendor_files, shim_rels)
  vendor_hash <- unname(tools::md5sum(file.path(vendor, compare_files)))
  inst_hash <- unname(tools::md5sum(file.path(inst, compare_files)))
  expect_identical(inst_hash, vendor_hash)

  for (rel in c("inst/biblioshiny/biblioAI.R",
                "inst/biblioshiny/contentAnalysisServer.R",
                "inst/biblioshiny/ui.R")) {
    expect_identical(unname(tools::md5sum(file.path(vendor, rel))),
                     unname(tools::md5sum(file.path(inst, rel))))
  }
  biblio_ai <- readLines(file.path(inst, "inst/biblioshiny/biblioAI.R"), warn = FALSE)
  expect_true(any(grepl("ollama_ai <- function", biblio_ai, fixed = TRUE)))
  expect_true(any(grepl("loadOllamaSettings <- function", biblio_ai, fixed = TRUE)))

  vendor_server <- readLines(file.path(vendor, "inst/biblioshiny/server.R"), warn = FALSE)
  inst_server <- readLines(file.path(inst, "inst/biblioshiny/server.R"), warn = FALSE)
  expect_true(all(vendor_server %in% inst_server))
  expect_identical(unname(tools::md5sum(file.path(vendor, "inst/biblioshiny/server.R"))),
                   unname(tools::md5sum(file.path(inst, "inst/biblioshiny/server.R"))))

  vendor_libraries <- readLines(file.path(vendor, "inst/biblioshiny/libraries.R"), warn = FALSE)
  inst_libraries <- readLines(file.path(inst, "inst/biblioshiny/libraries.R"), warn = FALSE)
  expected_library_edits <- c(
    "    if (pkg %in% rownames(installed.packages())) {",
    "      if (!is.na(min_ver)) {"
  )
  expect_setequal(setdiff(vendor_libraries, inst_libraries), expected_library_edits)
  expect_true(any(grepl("jBibliometrix compatibility/performance shim", inst_libraries, fixed = TRUE)))
  expect_true(any(grepl("JBIBLIOMETRIX_MANAGED_APP", inst_libraries, fixed = TRUE)))
  expect_true(any(grepl("install.packages(pkg)", inst_libraries, fixed = TRUE)))
})
