# jBibliometrix Architecture

## Purpose and scope

`jBibliometrix` is a jamovi module that provides a controlled launcher for the
Ollama-enabled Biblioshiny application bundled in the pinned
`biblioshiny_ollama` source package. Version 1.0.0 does **not** embed Shiny in
the jamovi process. It runs the customized Shiny application in an independent
standalone `Rscript` process and opens it in the system browser only after the
HTTP server answers.

The authoritative upstream source is pinned at commit
`56574a42cf60dcce5a8cec848f3210b4fe73c146` in
`vendor/biblioshiny_ollama/` (see `vendor/UPSTREAM_VERSION`). The installable
source copy used by the module is `inst/biblioshiny_ollama/`. The customized
Ollama implementation in that package (`ollama_ai()`, provider routing,
Ollama settings UI/server logic) is kept intact; the module installs this
local source package into a dedicated user library rather than relying on a
CRAN `bibliometrix` build.

## Discovered upstream entry point

- R package: `bibliometrix`, version `5.4.1.9001`, licence `GPL-3`.
- Package entry point: `R/biblioshiny.R` ->
  `bibliometrix::biblioshiny(host, port, launch.browser, maxUploadSize, max.rows)`.
- That function sets `shinyOptions(maxUploadSize = ...)` and
  `shinyOptions(biblioshiny.max.rows = ...)`, then calls
  `shiny::runApp(system.file("biblioshiny", package = "bibliometrix"), ...)`.
- The Shiny application lives in `inst/biblioshiny/` (`ui.R`, `server.R`,
  `biblioAI.R`, `contentAnalysisServer.R`, `libraries.R`, `utils.R` and
  supporting files).
- Ollama-specific additions are in `inst/biblioshiny/biblioAI.R`
  (`ollama_ai()`, provider routing, settings helpers),
  `inst/biblioshiny/server.R`, `inst/biblioshiny/ui.R`, and
  `inst/biblioshiny/contentAnalysisServer.R`. They are preserved from upstream.

## Runtime and process strategy

### Dependency isolation

- Required standalone runtime: system/user `Rscript` with the Shiny
  application packages available. The runtime is detected in this order:
  explicit `Rscript` override, `PATH`, macOS standard locations, Windows
  standard locations, Linux standard locations. Every candidate is validated
  with `Rscript --version`.
- The customized `bibliometrix` package and missing Shiny dependencies are
  installed into a dedicated writable library:
  `<R_user_dir("jBibliometrix", "data")>/R-library` (overridable with
  `JBIBLIOMETRIX_DATA_DIR` for tests/administration).
- `inst/scripts/setup_dependencies.R` installs missing CRAN dependencies and
  then `R CMD INSTALL`s the pinned local source package from
  `inst/biblioshiny_ollama`. It requires no administrator privileges and never
  writes into jamovi's private R library. Missing packages or offline failures
  are reported with the exact failing package/setup command.
- All child processes (preflight probe, setup script, and Shiny launcher) use
  an explicit sanitized environment built by `standalone_child_env()`:
  jamovi's inherited `R_HOME`, `R_LIBS`, `R_LIBS_*`, `R_PROFILE*`,
  `R_ENVIRON*`, `JAMOVI_*`, and related bundled-runtime variables are removed,
  and `R_LIBS` is set to the dedicated library. This prevents jamovi's bundled
  library (which can contain older packages such as `curl` 6.2.3) from
  shadowing the selected standalone R runtime. As defense in depth, the probe
  and standalone scripts also filter any `modules/base/R` path from
  `.libPaths()`.
- Before every launch, the module runs a short `Rscript --vanilla -e ...`
  preflight probe with the selected runtime and dedicated library prepended.
  It checks all app requirements, minimum versions, and verifies that the
  installed `bibliometrix` is the customized Ollama-enabled build at the pinned
  source version. If preflight fails, the module automatically runs
  `setup_dependencies.R` with the same selected runtime and clean environment
  (forcing the customized package install when its check failed), re-runs
  preflight, and only starts Shiny if preflight then passes. Otherwise it
  reports an actionable error including the setup output tail and does not
  start a half-working server.

### Process lifecycle

- `Open Biblioshiny` validates host/port/config, refuses to launch when the
  configured port is occupied by another process, rejects/cleans stale state,
  starts an independent `Rscript --vanilla <launch_biblioshiny.R> ...` child
  using `processx` with `cleanup = FALSE` and `clean = FALSE`, redirects
  stdout/stderr to per-launch log files, and stores PID/metadata in
  `<data dir>/biblioshiny_state.json`.
- Arguments are passed as an argv vector (no shell concatenation). The child
  script parses `--key=value` pairs, prepends the dedicated library, applies
  `JBIBLIOMETRIX_MANAGED_APP=1`, and calls
  `bibliometrix::biblioshiny(..., launch.browser = FALSE)`. Biblio AI settings
  remain in the Biblioshiny web application.
- An atomic lock directory serializes launch/stop operations. A fresh state
  with a live, identity-verified PID prevents duplicate launch and is reused
  by `Open Biblioshiny` / `Open Existing Session`.
- Process identity is verified by reading the process command line and
  matching the random per-launch `--instance-token=...` passed to the launcher.
  Stale dead PIDs, missing processes, and PID-reuse/unrelated processes are
  never killed; stale metadata is removed and reported.
- `Stop Biblioshiny` only terminates a live process whose command line matches
  the saved instance token. It sends SIGTERM with a grace period, then SIGKILL
  if needed (Windows uses `TerminateProcess` via `ps`). Logs are kept.
- **jamovi-close behaviour:** the Shiny process is intentionally detached and
  survives closing jamovi so a running analysis/session is not lost. Metadata
  stays in the user data directory. Reopening the analysis and clicking
  `Open Biblioshiny` or `Open Existing Session` reuses the verified running
  session; `Stop Biblioshiny` ends it. If the process disappeared while jamovi
  was closed, the next check removes the stale metadata.

### Readiness and browser

- After spawning, the module polls `GET http://<host>:<port>/` using short
  curl timeouts until a 2xx/3xx response or the configurable startup timeout
  (default 180 s; the first Shiny UI render can take over a minute on a cold runtime). It monitors the child process so an early exit fails fast.
- Browser launch (system default via `/usr/bin/open`, `xdg-open`, or
  `utils::browseURL`) happens only after readiness. If startup fails or times
  out, the module reads the log tail, terminates only the process it just
  started (verified by token), removes metadata, and reports troubleshooting
  details. A browser launch failure is a warning, not a server failure.
- `Open Existing Session` reopens the verified managed session URL without
  starting a new process. `Check Server Status` reports process identity,
  HTTP readiness, server URL/PID/Rscript/source version, and logs.

### Biblio AI

- The customized upstream Biblio AI/Ollama implementation is preserved inside
  the bundled source package. The Jamovi module does not expose, probe, or
  override its settings. Users configure Biblio AI from the Biblioshiny web
  settings after the browser opens.

## Module structure and data flow

- `jamovi/biblioshiny.a.yaml`: analysis options (4 Action buttons + config).
- `jamovi/biblioshiny.r.yaml`: results items (HTML status, details,
  startup messages, error/troubleshooting).
- `R/biblioshiny.b.R`: jamovi R6 analysis class; maps actions to manager
  functions, catches errors, renders results. Never runs Shiny in-process.
- `R/runtime_config.R`: validation, paths, source version, state JSON/lock.
- `R/dependencies.R`: Rscript detection, sanitized child environment, preflight,
  automatic setup invocation, and HTTP readiness.
- `R/process_manager.R`: launch/stop/status, identity checks, logs, browser.
- `inst/scripts/launch_biblioshiny.R`: standalone Shiny launcher.
- `inst/scripts/stop_biblioshiny.R`: standalone verified stop helper.
- `inst/scripts/setup_dependencies.R`: dedicated-library dependency installer.
- `inst/biblioshiny_ollama/`: pinned customized source package installed by
  setup.
- `tests/testthat/`: automated tests (all external commands are local; no
  network required except optional manual setup).

## Upstream shims

- `inst/biblioshiny_ollama/inst/biblioshiny/libraries.R`: caches
  `installed.packages()` once and, when `JBIBLIOMETRIX_MANAGED_APP=1`, refuses
  to download/install packages during Shiny startup (preflight/setup owns
  installation). Standalone upstream use retains the original
  `install.packages()` fallback.
- The vendor copy remains pristine; tests compare all files byte-for-byte
  except this documented shim. See `docs/UPSTREAM_CHANGES.md`.

## Implementation status and verification

Implemented:

1. Module metadata and scaffolding (`jBibliometrix` 1.0.0, GPL-3), pinned
   upstream source copy and `UPSTREAM_VERSION` metadata, vendor pristine git
   checkout.
2. Configuration/state, Rscript detection/preflight, automatic dedicated-library
   dependency setup, sanitized child environments, process lifecycle,
   token-based identity checks, logs, and browser readiness flow.
3. Standalone `launch_biblioshiny.R`, `stop_biblioshiny.R`, and
   `setup_dependencies.R` scripts; jamovi analysis/options/results YAML and R6
   class; generated files via `jmvtools::prepare()`.
4. Automated testthat suite covering every required scenario with local HTTP
   and fake-process fixtures.
5. Required docs: `README.md`, `docs/INSTALL_MACOS_ARM64.md`,
   `docs/INSTALL_WINDOWS.md`, `docs/TROUBLESHOOTING.md`,
   `docs/OLLAMA_CONFIGURATION.md`, `docs/UPSTREAM_CHANGES.md`, and this file.

Executed on the build host (macOS 15.8.5 Intel x86_64, standalone R 4.6.0 at
`/usr/local/bin/Rscript`; jamovi 2.7.31; `jmvtools` 28.3):

- `jmvtools::prepare("jBibliometrix")` succeeded and generated the R/JS/UI/meta
  files; `0000.yaml` records `authors: [MinhToan]`, date `2026-12-27`.
- Dependency setup installed pinned customized `bibliometrix` 5.4.1.9001 into a
  temporary dedicated library (`--skip-cran`, because system R 4.6.0 already
  had all 52 required CRAN/app packages). Preflight then reported `ok: TRUE`
  with no missing/version/custom problems.
- Automated tests passed (see final test log; the preservation test excludes
  only the two documented shim files, and setup-script tests cover help/bad
  arguments/offline missing packages/invalid source/local minimal install).
- Real integration launch: `launch_biblioshiny()` with preflight, the temporary
  dedicated library, loopback port, `browser = "none"`, and a 180 s timeout
  reached HTTP readiness, served the 1.18 MB Biblioshiny HTML page, reported
  the expected source version, and `stop_biblioshiny()` stopped the managed
  PID and removed state. The first Shiny UI render on this host took tens of
  seconds (about 22 s warmed / 71 s in a cold direct run), which is why the
  default startup timeout is 180 s.
- `jmvtools::install("jBibliometrix")` build/install result, artifact path,
  and `.jmo` content inspection are recorded in the final delivery report.

Limitations: macOS ARM64 and Windows were not executed on this Intel macOS
host; their paths/commands are implemented/documented only. Shiny is not
embedded in jamovi v1.0.0 (browser UI in independent process); the upstream
app's own online UI lookups and AI features require user-provided connectivity/
services; Ollama/models are never auto-installed, started, or downloaded.
