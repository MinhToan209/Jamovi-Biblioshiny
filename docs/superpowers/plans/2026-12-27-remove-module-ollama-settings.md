# Remove Module Ollama Settings Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Keep the pinned customized `biblioshiny_ollama` source package while removing all Ollama configuration, probing, and status information from the Jamovi module UI and launcher workflow.

**Architecture:** Jamovi will configure only the Shiny server and process lifecycle. The launcher will set only the managed-app marker needed to prevent runtime package installation; it will not pass Ollama URL/model values or override upstream settings. The bundled upstream Biblioshiny web application remains responsible for Biblio AI settings.

**Tech Stack:** R, R6/jmvcore, jamovi YAML, processx/ps/curl/jsonlite, testthat, jmvtools.

**Spec:** Approved user request: use `https://github.com/MinhToan209/biblioshiny_ollama` instead of the original package; Jamovi Biblioshiny needs no Ollama information; users configure Biblio AI in the Biblioshiny web settings.

## Global Constraints

- Keep upstream pinned at commit `56574a42cf60dcce5a8cec848f3210b4fe73c146`.
- Do not replace the customized package with CRAN `bibliometrix`.
- Do not auto-start, install, download Ollama, or download Ollama models.
- Do not expose Ollama URL/model/status fields in the Jamovi module.
- Keep independent detached `Rscript` execution, HTTP readiness, safe argv, logs, duplicate prevention, and managed-process stop behavior.
- Keep GPL-3 licensing and document the customized upstream source.

## Review Focus

- A generated Jamovi UI must contain no Ollama options or Ollama result panel.
  Test: generated option metadata and result rendering contain no Ollama field.
- The launcher must accept no Ollama arguments and must not inject Ollama environment variables.
  Test: launcher rendering/argument tests reject removed arguments and assert only `JBIBLIOMETRIX_MANAGED_APP` is set.
- A launch must work when Ollama is absent because Ollama is no longer a module precondition or probe.
  Test: process-manager launch fixture succeeds without any Ollama endpoint and records no Ollama arguments.
- Existing state/config must not retain module Ollama values.
  Test: runtime config and managed state assertions contain only host, port, Rscript, library, upload, and process metadata.
- The customized upstream Ollama implementation must remain bundled.
  Test: preservation test still checks `biblioAI.R` and all non-shim upstream files against the pinned vendor checkout.

---

### Task 1: Remove Ollama fields from Jamovi configuration and result presentation

**Files:**
- Modify: `jBibliometrix/jamovi/biblioshiny.a.yaml`
- Modify: `jBibliometrix/R/biblioshiny.b.R`
- Test: `jBibliometrix/tests/testthat/test-scripts-rendering.R`
- Test: `jBibliometrix/tests/testthat/test-runtime-config.R`

**Interfaces:**
- `config_from_options(opts)` will consume only non-Ollama module options.
- `render_action_result()` and `render_welcome()` will update application, server, startup, error, and troubleshooting results without an Ollama result item.

- [x] **Step 1: Add failing assertions** that the analysis YAML has no `ollamaUrl` or `ollamaModel`, generated/rendered result names have no `ollamaStatus`, and welcome/action output does not mention Ollama configuration.
- [x] **Step 2: Run the focused tests** and verify they fail against the current UI/configuration.
- [x] **Step 3: Remove the two Ollama options from `biblioshiny.a.yaml`**, remove Ollama-specific result rendering and welcome text from `biblioshiny.b.R`, and replace troubleshooting item 4 with instructions to configure Biblio AI in the opened Biblioshiny web application.
- [x] **Step 4: Regenerate Jamovi files** with `Rscript --vanilla -e 'jmvtools::prepare("jBibliometrix")'`.
- [x] **Step 5: Run focused tests** and verify the UI/configuration tests pass.

### Task 2: Remove Ollama configuration from runtime and process management

**Files:**
- Modify: `jBibliometrix/R/runtime_config.R`
- Modify: `jBibliometrix/R/process_manager.R`
- Modify: `jBibliometrix/tests/testthat/test-process-manager.R`
- Modify: `jBibliometrix/tests/testthat/test-runtime-config.R`
- Modify or remove: `jBibliometrix/tests/testthat/test-ollama-http.R`

**Interfaces:**
- `validate_config()` and `config_from_options()` will return no `ollamaUrl` or `ollamaModel`.
- `launch_biblioshiny()` will launch without `check_ollama()`, Ollama warnings, or Ollama launcher arguments.
- `get_status()` will report process/HTTP status only and will not accept or use Ollama status options.

- [x] **Step 1: Add failing tests** for config omission, no Ollama probe during launch/status, and no Ollama values in managed state/results.
- [x] **Step 2: Run the focused process/config tests** and verify they fail.
- [x] **Step 3: Remove Ollama validation/defaults from `runtime_config.R`; remove Ollama probing, result fields, state fields, and argv entries from `process_manager.R`.**
- [x] **Step 4: Replace Ollama-specific process tests with a launch-without-Ollama test; retain generic HTTP readiness tests only where they test Biblioshiny readiness.
- [x] **Step 5: Run focused tests and verify all pass.

### Task 3: Simplify the standalone launcher and preserve upstream source

**Files:**
- Modify: `jBibliometrix/inst/scripts/launch_biblioshiny.R`
- Modify: `jBibliometrix/tests/testthat/test-scripts-rendering.R`
- Modify: `jBibliometrix/tests/testthat/test-preservation.R`
- Modify: `jBibliometrix/docs/UPSTREAM_CHANGES.md`
- Modify: `jBibliometrix/LICENSE`

**Interfaces:**
- `parse_launch_args()` will accept `host`, `port`, `library`, `max-upload-mb`, and `instance-token`.
- The launcher will set `JBIBLIOMETRIX_MANAGED_APP=1` only; it will not set `OLLAMA_HOST`, `OLLAMA_BASE_URL`, or `OLLAMA_MODEL`.
- `inst/biblioshiny_ollama/inst/biblioshiny/server.R` will match the pinned vendor source again; only the managed dependency `libraries.R` shim remains intentional.

- [x] **Step 1: Add failing script/preservation assertions** for removed Ollama arguments/environment output and the single remaining upstream shim.
- [x] **Step 2: Run focused script/preservation tests** and verify they fail.
- [x] **Step 3: Remove Ollama launcher arguments, parsing, log output, and environment injection; restore the bundled `server.R` from the pinned vendor copy; update preservation allowlist and upstream-change documentation.
- [x] **Step 4: Run focused tests and verify the customized `biblioAI.R` and all other upstream files remain preserved.

### Task 4: Update documentation and build artifact

**Files:**
- Modify: `README.md`
- Modify: `jBibliometrix/docs/ARCHITECTURE.md`
- Modify: `jBibliometrix/docs/OLLAMA_CONFIGURATION.md`
- Modify: `jBibliometrix/docs/TROUBLESHOOTING.md`
- Modify: `jBibliometrix/docs/INSTALL_MACOS_ARM64.md`
- Modify: `jBibliometrix/docs/INSTALL_WINDOWS.md`
- Modify: `jBibliometrix/docs/UPSTREAM_CHANGES.md`

- [x] **Step 1: Update docs** to state that Jamovi does not configure/probe/report Ollama and that users configure Biblio AI inside the Biblioshiny web settings; retain the pinned GitHub source and dependency/build instructions.
- [x] **Step 2: Run the complete test suite**:
  `Rscript --vanilla -e 'testthat::test_local("jBibliometrix")'`
- [x] **Step 3: Build and install the module**:
  `Rscript --vanilla -e 'jmvtools::install("jBibliometrix")'`
- [x] **Step 4: Inspect `jBibliometrix_1.0.0.jmo`** to confirm generated UI, launcher, pinned source, and `UPSTREAM_VERSION` are included and no removed Jamovi Ollama option exists.
- [x] **Step 5: Run a real managed launch/stop smoke test** with the dedicated dependency library, verify HTTP readiness and clean stop, and record the result.
