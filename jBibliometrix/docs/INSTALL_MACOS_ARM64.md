# macOS Installation (Apple Silicon ARM64 and Intel)

This guide covers installing jBibliometrix on macOS. The module itself is pure
R and architecture-independent; the architecture matters for choosing a
standalone `Rscript` installation and its paths.

> **Verification note:** The released v1.0.0 package was built and tested
> end-to-end on **macOS 15.8.5 Intel x86_64** with system R 4.6.0
> (`/Library/Frameworks/R.framework/Versions/4.6-x86_64/...`). The Apple
> Silicon ARM64 commands below are documented but were **not executed** on the
> Intel test host.

## 1. Install jamovi

Install jamovi from <https://www.jamovi.org/download.html> and confirm it
launches.

## 2. Install a standalone R runtime (including `Rscript`)

Do not rely on the R runtime bundled inside jamovi; jBibliometrix launches
Shiny with a normal standalone `Rscript`.

**Apple Silicon (ARM64):**

```sh
# Option A: official CRAN macOS ARM64 installer (.pkg) from
# https://cran.r-project.org/bin/macosx/
# Typical binary path:
# /Library/Frameworks/R.framework/Versions/4.6-arm64/Resources/bin/Rscript

# Option B: Homebrew (native arm64 shell)
brew install r
/opt/homebrew/bin/Rscript --version
```

**Intel (x86_64):**

```sh
# Option A: official CRAN macOS Intel installer (.pkg)
# Typical binary path:
# /Library/Frameworks/R.framework/Versions/4.6-x86_64/Resources/bin/Rscript
# or the framework symlink /Library/Frameworks/R.framework/Resources/bin/Rscript

# Option B: Homebrew under Rosetta/Intel prefix
arch -x86_64 /usr/local/bin/brew install r
/usr/local/bin/Rscript --version
```

The module auto-detects `Rscript` in this order: explicit `Rscript path`
override, then `PATH`, then `/usr/local/bin/Rscript`,
`/opt/homebrew/bin/Rscript`, and
`/Library/Frameworks/R.framework/Resources/bin/Rscript` on macOS. Every
candidate is validated with `Rscript --version`. If you use a versioned
framework path (such as `4.6-arm64`), enter its full path in the module's
**Rscript path (optional override)** field or ensure a symlink/`Rscript` is on
`PATH`.

Confirm a real standalone runtime:

```sh
Rscript --version
Rscript --vanilla -e 'cat(R.version.string, "\n"); cat(R.home(), "\n")'
```

## 3. Obtain the module source

```sh
git clone <your-jBibliometrix-repository-url> jBibliometrix-repo
cd jBibliometrix-repo
# The module directory is ./jBibliometrix
```

If you received a source archive, extract it and `cd` into the directory that
contains `jBibliometrix/DESCRIPTION`.

## 4. Install dependencies into the dedicated user library

Run the setup script with the standalone `Rscript`. It installs missing/app
CRAN packages and always installs the **pinned local customized**
`bibliometrix` source package into jBibliometrix's own library. It requires no
`sudo` and never writes to jamovi's private R library. This step can be
skipped: **Open Biblioshiny** automatically runs the same setup with the
selected standalone `Rscript` (in a clean environment without jamovi's
`R_LIBS`/`R_HOME`) whenever preflight finds missing/outdated dependencies or a
non-customized `bibliometrix`, then re-runs preflight before launching Shiny.

Default data directory on macOS:
`~/Library/Application Support/org.R-project.R/R/jBibliometrix`
(the exact path is resolved by `tools::R_user_dir("jBibliometrix", "data")`).
Default dedicated library:
`~/Library/Application Support/org.R-project.R/R/jBibliometrix/R-library`.
Override with `--library=` or the `JBIBLIOMETRIX_DATA_DIR` environment
variable.

From the repository root, explicitly:

```sh
# Use the full ARM64 or Intel Rscript path you verified above if needed.
RSCRIPT="$(command -v Rscript)"

"$RSCRIPT" --vanilla jBibliometrix/inst/scripts/setup_dependencies.R \
  --source="$PWD/jBibliometrix/inst/biblioshiny_ollama" \
  --library="$HOME/Library/Application Support/org.R-project.R/R/jBibliometrix/R-library"
```

Or rely on the defaults:

```sh
Rscript --vanilla jBibliometrix/inst/scripts/setup_dependencies.R
```

Notes:

- The script prints the selected R runtime, dedicated library, pinned source,
  and installed `bibliometrix` version. It uses CRAN
  `https://cloud.r-project.org` by default; pass `--repos=URL` for a mirror.
- If all required CRAN/app packages are already available to that `Rscript`
  (for example, installed in system R), add `--skip-cran` to install only the
  pinned local package.
- Add `--offline` to forbid any download; missing packages then produce an
  actionable failure message listing them.
- Add `--force` to reinstall the customized local package.
- If a CRAN source package needs compilation, install the matching Xcode
  Command Line Tools (`xcode-select --install`). Precompiled macOS binaries
  are normally used when available.

To verify the dedicated library without launching jamovi:

```sh
Rscript --vanilla -e '
  lib <- path.expand("~/Library/Application Support/org.R-project.R/R/jBibliometrix/R-library")
  .libPaths(c(lib, .libPaths()))
  print(packageVersion("bibliometrix"))
  stopifnot(any(grepl("ollama_ai <- function",
    readLines(file.path(lib, "bibliometrix", "biblioshiny", "biblioAI.R"), warn = FALSE),
    fixed = TRUE)))
  cat("Customized bibliometrix OK\n")
'
```

## 5. Prepare, build, and install the jamovi module

From the repository root:

```sh
Rscript --vanilla -e 'jmvtools::prepare("jBibliometrix")'
Rscript --vanilla -e 'jmvtools::install("jBibliometrix")'
```

Expected build artifact: `jBibliometrix_1.0.0.jmo` (the exact directory is
reported by `jmvtools::install`). `jmvtools::install` uses the jamovi found on
this Mac (tested with jamovi 2.7.31 at `/Applications/jamovi.app`). If it does
not install into jamovi automatically, install the generated `.jmo` through
jamovi's module installation UI (**Modules → Install module…**, or the `+`
control in the module library) and restart jamovi if prompted.

Verify the module appears under **Bibliometrics → Biblioshiny**.

## 6. First launch and manual integration checklist

1. Open jamovi, create/open a dataset, and select **Bibliometrics →
   Biblioshiny**.
2. Keep defaults (`127.0.0.1`, port `3838`, browser `System default browser`,
   timeout `180` s) unless port 3838 is busy.
3. Ensure the dedicated library exists as shown in the setup output.
4. Click **Open Biblioshiny**. The first Shiny UI render can take tens of
   seconds (observed ~20–70 s on the Intel test host); wait for the browser
   to open automatically only after HTTP readiness.
5. Confirm the browser shows Biblioshiny and the results panel lists
   application status, server URL, PID, Rscript path/version, source version
   (`5.4.1.9001 (upstream 56574a4)`), startup messages and logs.
6. Click **Check Server Status** and confirm RUNNING/ready and the same PID.
7. Click **Open Biblioshiny** again while it is running: it must reuse the
   existing session and not spawn a duplicate.
8. Click **Open Existing Session**: it reopens the same URL without starting
   a new process.
9. Close jamovi while Biblioshiny is running, then reopen jamovi and the
   module: the Shiny process should still be running; **Open Existing
   Session** reopens it. Click **Stop Biblioshiny** to stop it (and verify
   the PID is gone).
10. Start a second manual launch attempt while a stale state/dead PID is
    simulated (for example kill the Shiny PID externally): the module should
    clean stale metadata and start fresh without killing unrelated processes.
11. Occupy port 3838 with another local server: **Open Biblioshiny** should
    refuse to launch and leave that server untouched.
12. On a fresh dedicated library, **Open Biblioshiny** automatically runs
    setup, re-runs preflight, and then starts Shiny. Preflight/setup/launcher
    child processes do not inherit jamovi's bundled `R_LIBS`/`R_HOME`.
13. With Ollama stopped, **Open Biblioshiny** still launches Biblioshiny;
    configure Biblio AI in Biblioshiny's own web settings after the browser
    opens. The module never starts/installs Ollama or pulls models.
14. Check logs under
    `~/Library/Application Support/org.R-project.R/R/jBibliometrix/logs/`.

## Manual standalone stop helper

If needed from a terminal:

```sh
Rscript --vanilla jBibliometrix/inst/scripts/stop_biblioshiny.R \
  --data-dir="$HOME/Library/Application Support/org.R-project.R/R/jBibliometrix" \
  --timeout=5
```

This only stops a PID whose command line matches the saved random instance
token; unrelated processes are never killed.

## Automated tests

```sh
Rscript --vanilla -e 'testthat::test_local("jBibliometrix")'
```

For more help, see [TROUBLESHOOTING.md](TROUBLESHOOTING.md).
