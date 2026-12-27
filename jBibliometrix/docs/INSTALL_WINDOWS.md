# Windows Installation

> **Verification note:** The v1.0.0 build/test host was macOS Intel. The
> Windows paths and commands below follow the module implementation and R's
> standard layout, but were **not executed** on Windows during this release.
> Please report any platform-specific issue with the logs from the user data
> directory.

## 1. Install prerequisites

1. **jamovi** from <https://www.jamovi.org/download.html>.
2. **R for Windows** from <https://cran.r-project.org/bin/windows/base/>.
   Install a normal standalone R (which includes `Rscript.exe`). The R runtime
   bundled inside jamovi is not used for Biblioshiny.
3. Optional: **Rtools** matching your R version if a CRAN source package must
   be compiled during dependency setup. Most CRAN packages install as Windows
   binaries automatically.

Typical `Rscript.exe` locations (auto-detection scans `PATH`,
`%ProgramFiles%\R\R-*\bin\Rscript.exe`,
`%ProgramFiles%\R\R-*\bin\x64\Rscript.exe`, `%ProgramFiles(x86)%`,
`%LOCALAPPDATA%`, and `C:\R` patterns):

- `C:\Program Files\R\R-4.6.0\bin\Rscript.exe` (64-bit R 4.2+)
- `C:\Program Files\R\R-4.1.3\bin\x64\Rscript.exe` (older layout)

In PowerShell, verify:

```powershell
$rscript = "C:\Program Files\R\R-4.6.0\bin\Rscript.exe"
& $rscript --version
& $rscript --vanilla -e "cat(R.version.string, `"`n`"); cat(R.home(), `"`n`")"
```

If R is elsewhere, enter the full path in the module's **Rscript path
(optional override)** field or put the folder containing
`Rscript.exe` on `PATH`.

## 2. Prepare the module source

Open PowerShell in the directory containing the `jBibliometrix` module folder
(for example, after downloading/extracting the repository). All commands below
run from the repository root, so the module is at `.\jBibliometrix`.

## 3. Install dependencies into the dedicated user library

R's Windows user data directory for this module is:

`%APPDATA%\R\data\R\jBibliometrix`

(Resolved by `tools::R_user_dir("jBibliometrix", "data")`; override the whole
data directory with the `JBIBLIOMETRIX_DATA_DIR` environment variable if
desired.) The dedicated library is:

`%APPDATA%\R\data\R\jBibliometrix\R-library`

Run the setup script with the standalone Rscript. It installs missing/app CRAN
packages and the pinned local customized `bibliometrix` source. It requires no
administrator privileges and does not modify jamovi's private R library:

```powershell
$rscript = "C:\Program Files\R\R-4.6.0\bin\Rscript.exe"
$data = Join-Path $env:APPDATA "R\data\R\jBibliometrix"

& $rscript --vanilla .\jBibliometrix\inst\scripts\setup_dependencies.R `
  --library="$(Join-Path $data 'R-library')" `
  --source=".\jBibliometrix\inst\biblioshiny_ollama"
```

Or rely on the defaults:

```powershell
& $rscript --vanilla .\jBibliometrix\inst\scripts\setup_dependencies.R
```

Useful flags:

- `--skip-cran` — if the selected R runtime already has all required CRAN/app
  packages; install only the pinned local package.
- `--offline` — forbid downloads; missing packages cause a clear failure that
  lists them.
- `--repos=URL` — use a mirror or local package repository.
- `--force` — reinstall the pinned customized `bibliometrix`.
- `--help` — usage.

The setup output prints the R runtime, dedicated library, pinned source, and
installed `bibliometrix` version. Confirm the dedicated library was created and
is writable; no elevation prompt is needed.

Verify the installed customized package:

```powershell
& $rscript --vanilla -e @'
lib <- file.path(Sys.getenv("APPDATA"), "R", "data", "R", "jBibliometrix", "R-library")
.libPaths(c(lib, .libPaths()))
print(packageVersion("bibliometrix"))
stopifnot(any(grepl("ollama_ai <- function",
  readLines(file.path(lib, "bibliometrix", "biblioshiny", "biblioAI.R"), warn = FALSE),
  fixed = TRUE)))
cat("Customized bibliometrix OK\n")
'@
```

## 4. Prepare, build, and install the module

From the repository root in PowerShell:

```powershell
& $rscript --vanilla -e "jmvtools::prepare('jBibliometrix')"
& $rscript --vanilla -e "jmvtools::install('jBibliometrix')"
```

This generates the jamovi files and builds `jBibliometrix_1.0.0.jmo` (the
build/install output reports the exact location). Install the `.jmo` into
jamovi if it is not installed automatically: open jamovi → **Modules** →
**Install module…** (or the `+` control in the module library), select the
generated `.jmo`, and restart jamovi if prompted.

The module appears under **Bibliometrics → Biblioshiny**. Host defaults to
`127.0.0.1` (loopback) and port `3838`. Use `127.0.0.1` or `localhost` unless
you intentionally need another interface.

## 5. First launch and manual integration checklist

1. Open jamovi, load/create a dataset, and open **Bibliometrics →
   Biblioshiny**.
2. Confirm defaults (host `127.0.0.1`, port `3838`, browser `System default
   browser`, startup timeout `180` s).
3. Click **Open Biblioshiny**. The browser opens only after the standalone
   Shiny process answers HTTP. The first UI render can take tens of seconds
   (the upstream app loads many packages and performs online UI lookups).
4. Confirm the results panel shows application status, server URL, PID,
   Rscript path/version, source version (`5.4.1.9001 (upstream 56574a4)`),
   startup messages and log paths.
5. Click **Check Server Status** to confirm RUNNING and HTTP ready.
6. Click **Open Biblioshiny** again: it reuses the live managed session and
   reports no duplicate process.
7. Click **Open Existing Session**: it reopens the same URL.
8. Close jamovi while Biblioshiny is running. The detached Shiny process is
   designed to survive closing jamovi. Reopen jamovi, open the module, and use
   **Open Existing Session**; then **Stop Biblioshiny** to end it and confirm
   the PID is gone.
9. Simulate a stale PID (kill the Shiny process externally) and click
   **Check Server Status** or **Open Biblioshiny**: stale metadata should be
   removed without terminating unrelated processes.
10. Occupy port 3838 with another process and try **Open Biblioshiny**: the
    module refuses to launch and does not kill/reuse that process.
11. If the dedicated library is empty or outdated, **Open Biblioshiny**
    automatically runs `setup_dependencies.R` with the selected standalone
    `Rscript`, re-runs preflight, and then starts Shiny. Setup/preflight/launcher
    child processes do not inherit jamovi's bundled `R_LIBS`/`R_HOME`.
12. Biblioshiny opens and works without Ollama running; configure Biblio AI in
    Biblioshiny's own web settings after the browser opens. The module never
    starts/installs Ollama or pulls models.
13. Logs are in
    `%APPDATA%\R\data\R\jBibliometrix\logs\` (`.out.log` and `.err.log`).

## Manual stop helper (PowerShell)

```powershell
& $rscript --vanilla .\jBibliometrix\inst\scripts\stop_biblioshiny.R `
  --data-dir="$env:APPDATA\R\data\R\jBibliometrix" `
  --timeout=5
```

Only a PID matching the saved instance token is stopped; unrelated processes
are never killed.

## Automated tests

```powershell
& $rscript --vanilla -e "testthat::test_local('jBibliometrix')"
```

See [TROUBLESHOOTING.md](TROUBLESHOOTING.md) and
[OLLAMA_CONFIGURATION.md](OLLAMA_CONFIGURATION.md) for details.
