---
name: author-dumplings-task
description: Create, review, or debug Dumplings tasks, including provider configuration, source discovery, installer tracking, deferred metadata through Ice.ps1, state handling, manifest updates, and dry-run validation.
---

# Author Dumplings tasks

## Runtime

Use PowerShell 7.6 or later (`pwsh`). Core loads the task provider and command modules selected through `Preset.yaml` and task configuration. For standalone checks or missing commands, use [Load Dumplings plugins](../use-dumplings-functions/references/plugin-loading.md). Do not add imports or a PackageModule bootstrap to task scripts.

## Workflow

1. Confirm the existing package with `winget search`. Normally have its first manifest version accepted before adding automation. For an unmerged new package, explicitly configure the [trusted pending-package fallback](../author-winget-manifest/references/submission/pending-packages.md) and review its dry manifests.
2. Read [Task lifecycle](references/task/lifecycle.md), [state, versions, and cache](references/task/state-version-cache.md), and [dependencies and providers](references/task/dependencies-and-providers.md).
3. Read the [manifest update contract](references/manifest/update-contract.md) before selecting installers, locales, queries, or replace mode.
4. Select the relevant source workflow: [source selection](references/sources/selection.md), [pages and releases](references/sources/pages-and-releases.md), [update feeds](references/sources/update-feeds.md), [wrappers and providers](references/sources/wrappers-and-providers.md), or [versionless sources](references/sources/versionless.md).
5. Select the relevant release workflow: [release metadata](references/release/workflow.md), [HTML and Markdown](references/release/html-markdown.md), or [feeds and line-oriented text](references/release/feeds-text.md).
6. Load [`$use-dumplings-functions`](../use-dumplings-functions/SKILL.md) before writing `Script.ps1`, then read only the networking, file, content, feed, browser, or external-module reference required by the task.
7. Find current examples in the [task example index](references/example-index.md). Open each named task directly and verify its assumptions.
8. Persist large records through [Transient evidence](../analyze-winget-installer/references/workflows/evidence.md).

Run a dry submission once the task produces the required version and installer state. Inspect the manifests under `Outputs/WinGet` and repeat after parsing, locale, or release-metadata changes. Apply changes through `CurrentState` and the manifest pipeline. Do not edit winget-pkgs YAML from `Script.ps1`.

## Design rules

Keep package-specific discovery in `Script.ps1` and reusable mechanics in the owning plugin. Create a shared provider when at least three tasks fetch the same source. Declare every dependency in `Config.yaml`.

Use the context commands in [Task lifecycle](references/task/lifecycle.md), with `param($Context)` in `Script.ps1`. Compare a candidate with `Get-DumplingsTaskUpdate`, enrich its returned `CandidateState`, then complete that decision once. `Register-DumplingsTaskIce` automatically targets an active uncompleted `PendingTaskUpdate.CandidateState` (or accepts explicit `-Update $Update`). Use `-InstallerTracking` when the version is available only from installer bytes. Keep required downloads and version parsing outside recoverable `try`/`catch` blocks. Isolate optional release metadata sources in separate `try`/`catch` blocks. Use the [state and Ice workflow](references/task/state-version-cache.md) when missing metadata needs a later retry.

Select full installers. Exclude updater, delta, and electron-builder portable artifacts. Use unambiguous asset filters and verify architecture from package or binary evidence. Cache reused downloads in `$Context.InstallerFiles`.

Delegate ordinary installer metadata updates to the manifest pipeline. When discovery needs installer bytes, retain the download for reuse and prefer an aggregate parser over repeated individual `Read-Product*` calls. Follow the [manifest update contract](references/manifest/update-contract.md) for analysis controls and hash-only entries. External `7z.exe` extraction is a task-local last resort for an unsupported custom wrapper and must never become parser or CI infrastructure.

Use response validators only when official pages, feeds, APIs, redirects, and browser access cannot expose the version. Prefer checksum/hash headers or an explicit upstream change token (`Validator = 'Value'` with `ValidatorValue`), then `ETag`, `Last-Modified`, and `Content-Length`. Confirm changed content with SHA256. Leave the `Last-Modified` fallback for `ReleaseTime` to the framework.

Set `ReleaseNotesUrl` only to a human-readable HTTP(S), text, or Markdown source. An API, JSON response, XML appcast, or other machine feed may supply content but not the public URL.

Never execute an installer on the host. Use `$analyze-winget-installer` for static evidence and complete its VM workflow before submitting a new or changed installer route. Static success does not replace unattended-install validation.

If host or VM security software flags an executable as a virus or malware, stop work on the affected package and warn the user. Follow [Stop on malware alerts](../analyze-winget-installer/references/workflows/installer-analysis.md#stop-on-malware-alerts).

## Validation

```powershell
.\Core\Index.ps1 -Name Vendor.Package -Dry -ThrottleLimit 1 -PassThru -EnableWrite $false -EnableMessage $false -EnableSubmit $false
.\Core\Index.ps1 -Name Vendor.Package -Force -EnableSubmit -Dry -ThrottleLimit 1 -EnableWrite $false -EnableMessage $false
.\Utilities\Testing\Test-TaskMetadataPreview.ps1 -Name Vendor.Package
Invoke-ScriptAnalyzer .\Tasks\Vendor.Package\Script.ps1
git diff --check
```

Review the result before enabling state writes. `-Dry` controls submission behavior, while legacy state writes and messaging have independent gates. Use the explicit overrides above during initial validation. They do not sandbox arbitrary code in a task script. For unmerged local drafts on the legacy `WinGet.Submission` route, pass `-LocalRepoPath <path-to-winget-pkgs>`; Cordis `WinGet.Publication` uses the configured `winget-read-chain` (`WinGet.Repository.Local` first, then `SpecterShell/winget-pkgs`). Use `Utilities/Testing/Test-TaskMetadataPreview.ps1` (add `-OfflineOnly` with `-Response` for built-in `GitHubReleaseBody` offline checks) to preview Ice metadata and WinGet length limits without running `Script.ps1` or downloading installers.
