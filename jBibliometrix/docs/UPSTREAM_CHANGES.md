# Upstream Changes and Preservation

## Pinned upstream source

- Repository: <https://github.com/MinhToan209/biblioshiny_ollama>
- Commit: `56574a42cf60dcce5a8cec848f3210b4fe73c146`
- Commit date: `2026-07-27T19:59:51+07:00`
- Commit subject: `remove redundant license files`
- Package: `bibliometrix`
- Upstream package version: `5.4.1.9001`
- License: `GPL-3`

The metadata is recorded in both `vendor/UPSTREAM_VERSION` and
`inst/UPSTREAM_VERSION`. The `vendor/biblioshiny_ollama/` directory is a
pristine git checkout at that exact commit; tests assert its `HEAD` and clean
`git status`. `inst/biblioshiny_ollama/` is the source tree installed into the
dedicated R library by `setup_dependencies.R`.

## What is preserved

- The customized Ollama implementation in
  `inst/biblioshiny/biblioAI.R` (`ollama_ai()`, provider routing, settings
  helpers), `contentAnalysisServer.R`, `ui.R`, and all other upstream files are
  copied without modification, except for the single narrow shim below.
- CRAN `bibliometrix` is never substituted. Dependency preflight and setup
  verify/install the pinned local source, and preflight checks for the
  customized `biblioAI.R` (`ollama_ai <- function`) and matching version.
- Upstream license and attribution files/metadata are kept; GPL-3 applies. See
  `jBibliometrix/LICENSE`.

The preservation test compares every file in `vendor/biblioshiny_ollama`
against `inst/biblioshiny_ollama` byte-for-byte (MD5) except this documented shim file, and asserts that the vendor checkout is clean.

## Documented shim

The only module-specific source change is the managed-startup dependency
handling/performance shim in `inst/biblioshiny/libraries.R`:

### Managed-startup dependency handling and performance in `inst/biblioshiny/libraries.R`

Upstream `libraries()` re-runs `installed.packages()` for every package and
calls `install.packages(pkg)` inside the Shiny startup path if a package is
missing or too old. Inside a jamovi-managed server this is undesirable: it may
download/install code while opening the module, require network access, or
stall startup. On the Intel test host the per-package scan alone made startup
very slow.

The shim:

- reads `installed.packages()` once (`installed_names`) and reuses it;
- skips minimum-version comparison when no minimum is present or blank;
- checks `JBIBLIOMETRIX_MANAGED_APP == "1"` (set by the launcher). If a
  package is missing/outdated in managed mode, it stops with an actionable
  message telling the user to run `setup_dependencies.R`; it never installs
  packages during Shiny startup;
- outside managed mode (standalone upstream use), retains the original
  `install.packages(pkg)` fallback.

Measured effect on the test host (`R 4.6.0`, dedicated library with pinned
`bibliometrix`): `libraries()` dropped from about 63 s to about 8 s in the
warmed test, and the module never attempts network package installation during
launch.

## Reproducing the diff

```sh
git -C jBibliometrix/vendor/biblioshiny_ollama rev-parse HEAD
git -C jBibliometrix/vendor/biblioshiny_ollama status --porcelain
diff -u jBibliometrix/vendor/biblioshiny_ollama/inst/biblioshiny/server.R \
        jBibliometrix/inst/biblioshiny_ollama/inst/biblioshiny/server.R
diff -u jBibliometrix/vendor/biblioshiny_ollama/inst/biblioshiny/libraries.R \
        jBibliometrix/inst/biblioshiny_ollama/inst/biblioshiny/libraries.R
```

## Updating to a newer upstream commit

1. Clone/fetch the new commit into `vendor/biblioshiny_ollama` and update both
   `UPSTREAM_VERSION` files (repository, commit, date, subject, package
   version, pin date).
2. Re-copy source into `inst/biblioshiny_ollama` excluding `.git`, then
   reapply/review the managed-startup shim above and update this document.
3. Update source version expectations in tests and reinstall the dedicated
   library with `setup_dependencies.R --force`.
4. Rerun `testthat::test_local("jBibliometrix")`, `jmvtools::prepare()`, build,
   and manual integration checks.
