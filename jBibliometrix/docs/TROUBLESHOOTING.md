# Troubleshooting

All errors are also shown in the module's **Error details** and
**Troubleshooting** results, including log paths and, for dependency failures,
the exact setup command. Logs are in `<data dir>/logs/`.

Data directory resolution: `tools::R_user_dir("jBibliometrix", "data")`,
overridable with `JBIBLIOMETRIX_DATA_DIR`.

- macOS: `~/Library/Application Support/org.R-project.R/R/jBibliometrix`
- Windows: `%APPDATA%\R\data\R\jBibliometrix`
- Linux: `${XDG_DATA_HOME:-~/.local/share}/R/jBibliometrix`

## "No usable standalone Rscript executable was found"

- The module does not use jamovi's bundled R runtime. Install a normal R
  installation (CRAN) with `Rscript`, and ensure it is on `PATH` or in a
  standard location.
- Detection order: configured override → `PATH` → macOS standard paths
  (`/usr/local/bin`, `/opt/homebrew/bin`,
  `/Library/Frameworks/R.framework/Resources/bin`) → Windows standard paths →
  Linux paths (`/usr/bin`, `/usr/local/bin`, `/usr/lib/R/bin`, `/opt/R/*`).
- Each candidate is validated with `Rscript --version`.
- If you use a nonstandard/versioned path (for example
  `/Library/Frameworks/R.framework/Versions/4.6-arm64/Resources/bin/Rscript`),
  paste the full path into **Rscript path (optional override)** or create a
  symlink/put it on `PATH`.

## "The configured Rscript override is not usable"

Check the override path in **Server details**. Common causes: typo, path to a
directory instead of the executable, missing execute permission, or a shim
that does not respond to `--version`. Clear the override to use
auto-detection, or point it at the real executable:

```sh
Rscript --version
```

## Dependency preflight failed / missing packages / outdated packages

Before failing, **Open Biblioshiny** automatically runs the setup script with
the selected standalone `Rscript` when preflight finds missing/outdated
packages or a non-customized `bibliometrix`. It installs into the dedicated
user library, re-runs preflight, and only starts Shiny if preflight passes.
Setup runs with a clean environment: jamovi's inherited `R_HOME`, `R_LIBS`,
and `JAMOVI_*` variables are removed, and jamovi's bundled
`modules/base/R` library (which can contain older packages such as `curl`
6.2.3) is filtered from the probe and launcher library paths. The setup
output tail is included in the error if automatic setup fails.

The results panel lists missing packages, version issues, whether the
installed `bibliometrix` is the customized build, and the manual setup
command. Install/repair explicitly into the dedicated user library (no admin
rights):

```sh
Rscript --vanilla <module>/inst/scripts/setup_dependencies.R \
  --library="<data dir>/R-library" \
  --source="<module>/inst/biblioshiny_ollama"
```

- `--library` defaults to `<data dir>/R-library`.
- `--source` defaults to `<script dir>/../biblioshiny_ollama`.
- If the selected R already has all required CRAN/app packages, add
  `--skip-cran` to install only the pinned local package.
- If offline (`--offline`), missing packages cannot be downloaded; preinstall
  them into the same R runtime or use `--repos=URL` for an accessible/local
  repository.
- `--force` reinstalls the pinned local customized `bibliometrix`.
- Errors from CRAN installation include package names and installer messages;
  check internet/proxy/CRAN access, R version compatibility, and build tools
  on macOS/Windows if compilation is required.
- The module never writes into jamovi's private R library.

Note: preflight intentionally requires the **customized** `bibliometrix` from
`inst/biblioshiny_ollama` (`ollama_ai <- function`, version matching pinned
5.4.1.9001). A CRAN `bibliometrix` installation is rejected with a clear
message. If the error still reports an old package version such as `curl`
6.2.3, confirm the standalone `Rscript` override is not jamovi's bundled
`Rscript` and run the manual setup command above from a normal terminal. The
module never writes into jamovi's private R library.

## "Port <n> on <host> is already in use by another process"

The module checks the configured port before spawning and refuses to reuse or
terminate unmanaged processes. Choose another free port in the module options
or stop the other program yourself. Use **Check Server Status** to see if the
occupant is an unmanaged process.

## "A managed Biblioshiny process is already running..." / duplicate launch

If a live identity-verified managed session exists, **Open Biblioshiny**
reuses it (reports original PID/URL) and does not spawn a duplicate. If that
process is alive but does not answer HTTP within the short check, the module
returns `duplicate_unresponsive` and tells you to **Stop Biblioshiny** before
starting a new session. Try **Check Server Status** and inspect logs first; a
brand-new session may still be rendering (the first UI render can take tens
of seconds).

## Startup timeout

Default startup timeout is **180 seconds** (configurable 0.1–3600). The first
Biblioshiny UI request can be slow because the upstream app loads many
packages and performs online UI lookups (observed ~20–70 seconds on the Intel
test host; slower on cold caches or slow networks). If needed, increase
**Startup timeout (seconds)** and retry.

When a launch times out, the module stops only the process it spawned (verified
by instance token), removes session metadata, and shows the latest stdout and
stderr log tail in **Error details** / **Startup and action messages**.

## Startup failed early

The process exited before becoming HTTP-ready. Check the log tail and files:

- `<data dir>/logs/biblioshiny_YYYYMMDD_HHMMSS_<token>.out.log`
- `<data dir>/logs/biblioshiny_YYYYMMDD_HHMMSS_<token>.err.log`

You can run the launcher manually to see output directly (use a free port and
the same dedicated library):

```sh
Rscript --vanilla <module>/inst/scripts/launch_biblioshiny.R \
  --host=127.0.0.1 --port=3838 \
  --library="<data dir>/R-library" \
  --max-upload-mb=500 --instance-token=manualdebugtoken12345678
```

Common causes: wrong R runtime missing packages, dedicated library not created,
corrupt/unreadable library, network/filesystem permission issue, or a port
problem. Stop with Ctrl+C in that manual terminal; use **Stop Biblioshiny**
for module-managed sessions.

## Stale PID or PID reuse / "it will not be stopped or treated as ours"

Session metadata is stored in `<data dir>/biblioshiny_state.json` with a random
instance token passed as `--instance-token=...` in the launcher command line.
Process identity is verified by reading the process command line and matching
that token.

- Dead PID, corrupt metadata, invalid PID, or token mismatch → metadata is
  treated as stale, removed, and reported by **Check Server Status** /
  **Open Biblioshiny** / **Stop Biblioshiny**.
- An unrelated live process that happens to reuse the PID is **never killed**.
- **Stop Biblioshiny** refuses if identity cannot be verified.
- If you must reset metadata manually, use **Stop Biblioshiny** or delete
  `<data dir>/biblioshiny_state.json` only after confirming no managed process
  is running. Use the standalone helper below to stop safely.

## Closing jamovi / reopening the session

Biblioshiny is intentionally detached and **survives closing jamovi** so a
running analysis is not lost. Reopen the module and click **Open Existing
Session** (or **Open Biblioshiny**, which reuses the verified live session), or
**Stop Biblioshiny** to end it. If the process disappeared while jamovi was
closed, stale metadata is cleaned on the next check.

Standalone safe stop helper:

```sh
Rscript --vanilla <module>/inst/scripts/stop_biblioshiny.R \
  --data-dir="<data dir>" --timeout=5
```

It stops only a token-verified managed PID.

## Biblio AI configuration

The module does not check or configure Ollama. Biblioshiny still launches
without Ollama. After the browser opens, configure Biblio AI in Biblioshiny's
own web settings if those features are needed. The module never starts,
installs, or downloads Ollama or models. See
[OLLAMA_CONFIGURATION.md](OLLAMA_CONFIGURATION.md).

## Browser did not open

- Browser launch occurs only after the HTTP server responds. On timeout or
  startup failure no browser is opened.
- If browser launch fails, the server still runs and the results panel adds a
  warning; open the displayed **Server URL** manually in your browser.
- Use **Browser: System default browser** or **Do not open a browser**.
- On headless/remote machines without a desktop browser, choose **Do not open
  a browser** and copy the URL to a local browser (ensure the host/port is
  reachable; loopback `127.0.0.1` is local to the machine running jamovi).
- If the browser already opened the URL while the first UI is still rendering,
  wait for the page to finish loading; it can take tens of seconds.

## Configuration validation errors

- Host must be a hostname or IPv4 address (default `127.0.0.1`). Spaces, URL
  schemes, and invalid IPv4 values are rejected.
- Port must be a whole number 1–65535.
- Max upload size must be a whole number of MB 1–102400.
- Startup timeout must be 0.1–3600 seconds.
- Rscript path must not contain control characters.
- Browser must be `System default browser` (`system`) or `Do not open a
  browser` (`none`).

## Inspecting logs and state

- Logs: `<data dir>/logs/*.out.log` and `*.err.log` (kept after stop).
- State: `<data dir>/biblioshiny_state.json` (PID, token, URL, Rscript path,
  library, source version/commit, log paths, timestamps).
- Dedicated library: `<data dir>/R-library`.
- Operation lock: `<data dir>/biblioshiny_operation.lock` (short-lived; if a
  launch/stop operation is running wait and retry).

## Verified baseline (build host)

On macOS 15.8.5 Intel x86_64, R 4.6.0 at `/usr/local/bin/Rscript` (framework
`/Library/Frameworks/R.framework/Versions/4.6-x86_64`), with all required
CRAN/app packages already available to system R and the pinned customized
`bibliometrix` 5.4.1.9001 installed into the dedicated library, the automated
test suite passes and a real managed launch reaches HTTP-ready, serves
Biblioshiny, and stops cleanly. A cold upstream UI render can take many
seconds; use the default 180 s timeout or higher.
