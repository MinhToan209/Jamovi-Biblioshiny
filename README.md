# jBibliometrix 1.0.0

`jBibliometrix` is a jamovi module that launches the customized Ollama-enabled
**Biblioshiny** application from a pinned local `bibliometrix` source package.
The Shiny application runs in an independent `Rscript` process, never inside
jamovi's analysis thread. The module checks HTTP readiness before opening the
system browser and gives you explicit controls to stop, inspect, or reopen the
managed session.

- **Menu:** `Bibliometrics` → `Biblioshiny`
- **Actions:** `Open Biblioshiny`, `Stop Biblioshiny`, `Check Server Status`,
  `Open Existing Session`
- **Pinned upstream:** `MinhToan209/biblioshiny_ollama` at commit
  `56574a42cf60dcce5a8cec848f3210b4fe73c146` (`bibliometrix` 5.4.1.9001,
  GPL-3). The customized Ollama files are preserved; CRAN `bibliometrix` is
  not substituted.
- **License:** GPL-3. See [jBibliometrix/LICENSE](jBibliometrix/LICENSE).

## Highlights

- Independent detached Shiny process with PID/identity-token tracking, log
  files, duplicate-launch prevention, stale-PID cleanup, and occupied-port
  protection. Unrelated processes are never killed.
- Standalone `Rscript` detection order: explicit override, `PATH`, macOS,
  Windows, then Linux standard locations. Every candidate is validated with
  `Rscript --version`.
- Dependencies install into a dedicated user-writable library separate from
  jamovi's private R library, from the pinned local source package. No
  administrator privileges are required.
- Biblio AI is configured by the user inside Biblioshiny web settings after
  the application opens. The module does not expose, probe, or override Ollama
  settings.
- Loopback `127.0.0.1` defaults, validation of host/port/URLs, argv-based
  process launching (no shell concatenation), no stored API keys, and no
  executable downloads at Shiny startup.
- Results panel reports application status, server URL, PID, Rscript path,
  Biblioshiny source version, startup messages, error details,
  logs, and troubleshooting hints.

## Requirements

1. jamovi (generated minimum app version: 1.0.8; prepared/tested with jamovi
   2.7.31).
2. A **standalone R installation** with `Rscript` (including the CRAN
   packages installed by the setup script). The R runtime bundled inside
   jamovi is not used for the Shiny server. Tested with R 4.6.0.
3. Internet access for the one-time dependency setup unless the required CRAN
   packages are already available to the selected R runtime. The customized
   `bibliometrix` package is always installed from the bundled pinned source.
4. Optional: Ollama/Biblio AI, configured inside the Biblioshiny web app.

## Quick start

From a module checkout (replace `Rscript` with the full path if it is not on
`PATH`):

```sh
# 1. Verify the standalone runtime
Rscript --version

# 2. Optional pre-install: missing app packages and the pinned customized
#    bibliometrix go into jBibliometrix's dedicated user library (no admin
#    rights needed). Open Biblioshiny also runs this setup automatically when
#    preflight finds missing/outdated dependencies.
Rscript --vanilla jBibliometrix/inst/scripts/setup_dependencies.R

# 3. Prepare/generate jamovi files, build, and install the module
Rscript --vanilla -e 'jmvtools::prepare("jBibliometrix")'
Rscript --vanilla -e 'jmvtools::install("jBibliometrix")'
```

The selected standalone `Rscript` is run with a clean environment: jamovi's
bundled `R_HOME`/`R_LIBS` (which can contain older packages such as `curl`
6.2.3) are stripped from preflight, setup, and Shiny child processes, and the
dedicated library is always prepended.

The module's user data directory is resolved by
`tools::R_user_dir("jBibliometrix", "data")` and can be overridden with the
`JBIBLIOMETRIX_DATA_DIR` environment variable. It contains:

- `R-library/` — dedicated library for Shiny dependencies and the customized
  `bibliometrix` package
- `logs/` — per-launch stdout/stderr logs
- `biblioshiny_state.json` — managed PID/token/session metadata
- `biblioshiny_operation.lock/` — short-lived operation lock

To repair or pre-install dependencies explicitly:

```sh
Rscript --vanilla jBibliometrix/inst/scripts/setup_dependencies.R \
  --library="$HOME/Library/Application Support/org.R-project.R/R/jBibliometrix/R-library" \
  --source="$PWD/jBibliometrix/inst/biblioshiny_ollama"
```

Use `--offline` when missing packages must not be downloaded, `--skip-cran`
when the selected R already has the CRAN/app packages and only the customized
local package should be installed, `--repos=URL` for a mirror, and `--force`
to reinstall the local customized package. Run with `--help` for usage.

## Using the module

1. Open jamovi, load or create a dataset, and choose **Bibliometrics →
   Biblioshiny**.
2. Leave the defaults or set Host (`127.0.0.1`), Port (`3838`), optional
   Rscript path override, max upload size
   (`500` MB), browser mode (`System default browser` or `Do not open a
   browser`), and startup timeout (default `180` seconds; the first Shiny UI
   render can take over a minute on a cold runtime).
3. Click **Open Biblioshiny**. The module validates configuration, runs the
   dependency preflight, launches an independent `Rscript`
   process, waits until `GET http://<host>:<port>/` responds, and only then
   opens the browser. If preflight finds missing/outdated packages or a
   non-customized `bibliometrix`, the module automatically runs
   `setup_dependencies.R` with the selected standalone `Rscript`, re-runs
   preflight, and only starts Shiny if it passes. If setup, startup, or
   readiness fails or times out, no server is left behind and logs/setup
   output are shown.
4. **Check Server Status** reports readiness, PID, URL, Rscript, source
   version; **Open Existing Session** reopens a verified
   managed session; **Stop Biblioshiny** terminates only the token-verified
   managed process.
5. **Closing jamovi does not stop Biblioshiny.** The detached Shiny process
   survives so a running session is not lost. Reopen the module and use
   **Open Existing Session** or **Stop Biblioshiny**.

## Documentation

- [Architecture and process strategy](jBibliometrix/docs/ARCHITECTURE.md)
- [macOS installation (ARM64 and Intel)](jBibliometrix/docs/INSTALL_MACOS_ARM64.md)
- [Windows installation](jBibliometrix/docs/INSTALL_WINDOWS.md)
- [Troubleshooting](jBibliometrix/docs/TROUBLESHOOTING.md)
- [Ollama configuration](jBibliometrix/docs/OLLAMA_CONFIGURATION.md)
- [Upstream changes and preservation](jBibliometrix/docs/UPSTREAM_CHANGES.md)

## Testing

Run the automated test suite from the repository root:

```sh
Rscript --vanilla -e 'testthat::test_local("jBibliometrix")'
```

The tests cover Rscript detection/validation, invalid Rscript override,
dependency validation and setup error/install paths, automatic dependency
setup during launch, stripped jamovi child environments, missing dependencies,
port-in-use detection, duplicate launch, stale PID/unrelated live PID
safety, startup failure and timeout, launch without any Ollama configuration,
stop of a managed process, browser launch only after HTTP readiness, source
version metadata, and preservation of the customized Ollama files. External
commands and HTTP fixtures are local; no network is required for the automated
suite. See the installation docs for the manual integration checklist.

## v1.0.0 limitations

- Shiny is **not embedded** inside jamovi; it runs in the system browser via
  an independent process.
- Only macOS Intel x86_64 was executed end-to-end on the build host
  (macOS 15.8.5, R 4.6.0). macOS ARM64 and Windows paths/commands are
  implemented and documented but were not executed on this host.
- The first Biblioshiny UI render can be slow (tens of seconds; observed
  ~20–70 s on the Intel test host depending on cache/network) because upstream
  loads many packages and performs online UI lookups. The default startup
  timeout is therefore 180 s; increase it if needed.
- The module does not expose, probe, install, start, or configure Ollama, and
  does not pull models. Configure Biblio AI in the Biblioshiny web settings.
- The bundled upstream app still provides its own AI settings/API-key UI;
  jBibliometrix does not persist API keys or credentials.
- The pinned upstream source includes one small documented shim
  (managed-startup dependency handling/performance in `libraries.R`); see
  [UPSTREAM_CHANGES.md](jBibliometrix/docs/UPSTREAM_CHANGES.md).
