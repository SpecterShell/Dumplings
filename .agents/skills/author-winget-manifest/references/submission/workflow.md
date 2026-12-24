# Submission workflow

## Local validation

Complete [offline validation](../manifest/formatting-and-validation.md#iterative-formatting-and-final-validation) on the final saved manifest set. Check the [fixed headers and file layout](../manifest/model-and-files.md#file-set). The offline result does not replace repository, catalog, security, or installer-content checks.

Complete [VM validation](../../../analyze-winget-installer/references/workflows/vm-validation.md) for every distinct route before finalizing or submitting. Test the exact saved manifest through WinGet in the guest, including the default validation invocation and the family-specific switch and scope checks. Never run the unknown installer on the host.

## Pre-execution review

1. Download from the official source on the host without execution. Record the URL, redirect destination, architecture, SHA-256, Authenticode status and signer. Compare published digests and review any signer history available from the Dumplings plugin. Investigate discrepancies. Check GitHub attestations as described below and inspect installer structure statically. Do not duplicate ESRP's inner-file scanning.
2. Before any VM launch of an installer, portable program or extracted payload, complete the VirusTotal check below for the exact distribution bytes and Google Safe Browsing for all public manifest URLs and stable download destinations. Record timestamps, hashes, URLs and results. Missing credentials, errors, pending analyses and zero-engine reports are not clearance. Keep the package static-only until both required checks finish and findings are reviewed. When available, query MalwareBazaar by SHA-256 and URLhaus by public download URL only. Record unavailable supplemental lookups as not checked. Never send private or signed URLs. Stop on matches pending investigation.
3. After review, restore a clean guest. Download independently from the official URL in the guest. Verify SHA-256 before execution, either explicitly or through WinGet's enforced manifest hash check. Never override a mismatch. A changed hash restarts the review, even for rolling URLs. Recheck changed URLs before use.
4. Compare ARP, processes, network destinations, startup entries, scheduled tasks and services before and after installation. Record coverage gaps and investigate unexpected changes. Roll back and power off in a finally block. Validate the final manifest and run the task dry before opening the PR. Confirm the submitted bytes and URLs are still covered, then compare the pending PR projection and follow CI security results.

## GitHub artifact attestations

Before the first VM run, check each GitHub release download on the host. Use the official repository and the exact file WinGet downloads, including the outer ZIP. Repeat if the SHA-256 changes.

```powershell
gh attestation verify $File --repo $Repo --format json
```

When the release tag identifies the build commit, resolve it independently with `gh api "repos/$Repo/commits/$Tag" --jq .sha` and add `--source-digest $Commit` to verification. Check the exit code and compare the verified signer workflow, source ref and commit with the official release process. Save the JSON with the batch evidence and summarize the result, repository, workflow, commit and asset SHA-256 in the PR. Provenance does not establish malware safety or replace other checks.

If verification fails, inspect `gh api "repos/$Repo/attestations/sha256:$Hash"` using the lowercase SHA-256. An empty list or digest-specific 404 on a confirmed accessible public repository means no proof was found, not a pass. Continue other checks if upstream did not promise proof for that asset. Stop for review if promised proof is missing, a build proof fails verification, or the provenance conflicts with the release. Retry network, permission and rate-limit errors before execution; never report them as missing proof.

## VirusTotal preflight

Run [`Test-VirusTotal.ps1`](../../scripts/Test-VirusTotal.ps1) against the exact installer the manifest points at before opening the PR. The script needs `DSH_SECRET_VT_API_KEY`, looks the SHA-256 up first, and only uploads when VirusTotal has no report yet: files up to 32 MB post to `/files`, larger files ask `/files/upload_url` for a dedicated endpoint, which the public API accepts up to 650 MB. Polling waits 20 seconds between requests so the free tier's four lookups per minute are not exceeded.

```powershell
pwsh -File .agents/skills/author-winget-manifest/scripts/Test-VirusTotal.ps1 -Path C:\Path\To\setup.exe
pwsh -File .agents/skills/author-winget-manifest/scripts/Test-VirusTotal.ps1 -Sha256 $InstallerSha256 -NoUpload
```

Report the engine totals, for example `VirusTotal 0/68`, in the package report and in the PR body's validation section. Use `-NoUpload` when the artifact must not be shared publicly, and report that the check was hash-only. Apply these rules separately:

- If host or VM security software flags or blocks the artifact, stop immediately and warn the user. No other scan overrides that stop. Follow [Stop on malware alerts](../../../analyze-winget-installer/references/workflows/installer-analysis.md#stop-on-malware-alerts).
- A small number of generic detections confined to VirusTotal may proceed after manual review of the official source, SHA-256, exact verdicts and available host/VM evidence. A low count alone does not establish a false positive. Stop and escalate specific, widespread or corroborated detections or unresolved provenance concerns.
- For each affected installer, include its filename, official URL, SHA-256, VirusTotal permalink, analysis time (UTC), engine counts by status (including unsupported engines), each detecting engine and its exact category and label, and the scope and limits of local checks in the PR validation section. Do not claim the file is clean. Before publishing any PR body, remove host and VM security product names, versions, protection status, policies, exclusions and detection history, including from logs, and never expose local host or VM Windows usernames (normalize any `C:\Users\<username>\...` paths to `%LOCALAPPDATA%`, `%APPDATA%`, or `%USERPROFILE%`). Attribute public engine verdicts to VirusTotal only.
- Defer final acceptance to winget-pkgs CI. A blocking ESRP detection cannot be waived. Resolve the detection before requesting another validation run.

## Dumplings parser bypass

When an existing package must retain its authored installer metadata without running Dumplings' static parser stage, use the global submission preference:

```powershell
.\Core\Index.ps1 -Name Vendor.Package -Params @('-Force', '-EnableSubmit', '-Dry', '-SkipInstallerAnalysis', '-EnableWrite', $false, '-EnableMessage', $false)
```

For one automation task, set the equivalent model-specific option in `Config.yaml`:

```yaml
SkipInstallerAnalysis: true
```

Either setting reaches the update projection's `-SkipInstallerAnalysis` switch. It skips static parsing and nested extraction while keeping hash requirements, release-date handling, formatting, and validation active. Acquisition still depends on the supplied hashes/files and acquisition policy. Dry mode can read remote metadata and write local review files. State writes and messages have separate gates, disabled explicitly in the example. Neither dry mode nor parser bypass waives authoring evidence or VM validation.

## Repository and publication services

The root `Preset.yaml` selects `Presets/winget-repository.yaml` and `Presets/winget-publication.yaml`, binding `Task.Package` to `winget-publication` (`manifests`) and `winget-fonts-publication` (`fonts`). `Save-WinGetManifest` remains a separate local authoring operation.

`WinGet.Repository.Local` supplies a read-only local checkout and `WinGet.Repository.GitHub` supplies read, write, and PR capabilities backed by its bound credential. `WinGet.Repository.ReadChain` merges version listings and reads exact versions in source order. Only configured typed absence permits fallback; authorization failures, invalid documents, or a failed pinned read are not absence.

`WinGet.Publication` binds a reader, writer and, in PR mode, a PR target. It plans direct commits or same-repository/fork PRs with `winget-pkgs` action title prefixes (`New version:`, `Add version:`, `Update:`, `New package:`, `Remove version:`), customizable `PullRequestBody` attribution templates, `winget:pull-request-body` plugin hooks, and a 65,536-rune character limit. A dry invocation validates and returns the plan without remote writes, and writes local review content only when an output path is supplied. Package tasks use this route via their `publish` binding (inherited from the root preset unless overridden; an explicit `[]` disables publication). Configure pending baselines, author blocking, PR body settings, and version removal on the [publication instance](../../../../../Modules/Dumplings.Plugins/Plugins/WinGet.Publication/README.md#pr-policy).

## Candidate comparison failures

Dumplings retries the final branch comparison before creating a PR. A comparison failure emits a warning and continues submission without the empty-change and exact duplicate checks. A confirmed empty diff still stops submission, and a confirmed identical self-authored PR is preserved. Old PRs are closed only after the replacement PR is created successfully (preserving Ice deferred-metadata PRs and selected `NewPullRequest` references).

## Packages awaiting merge

If the package has no reference manifests yet, submission fails by default. The opt-in [pending-package workflow](pending-packages.md) (`PendingPackage` on `WinGet.Publication`) can use a trusted open PR as the template, update that PR in place, or create a separate PR. Review its trust, permission, and concurrency rules before enabling it.

For an existing package, [existing-package PR updates](existing-packages.md) (`ExistingPackage` on `WinGet.Publication`, or task override `WinGetExistingPackageAction: UpdatePullRequest`) can update a trusted pending PR in place. The selected PR may add one version and remove one older published version. The default remains `NewPullRequest`.

## Concurrent automation

Search current open PRs and linked package or update requests before treating a package or version as unclaimed. Account lists, title patterns, and branch names are only hints and do not prove the submitted manifests. Compare the exact identifier, version and changed files. Do not open a duplicate of a bot's submission for a changed versionless URL. In-place updates require the separate [existing-PR eligibility and trust checks](existing-packages.md); never add a bot to the trust list to bypass a conflict.

## Packages that cannot pass upstream validation

Stop the winget-pkgs route if the installer cannot complete unattended, including a blocking driver trust prompt. An alternate source such as [winget-extras](https://github.com/pl4nty/winget-extras) is a separate user-authorized option for non-security policy exclusions and never a validation bypass. Apply the [VirusTotal preflight](#virustotal-preflight) rules to security findings. Never route a blocked installer to another repository to bypass validation.

## Common blocking issues

Check for these before opening or updating a PR:

- `Manifest-Validation-Error`: invalid YAML, missing required fields, wrong schema, singleton manifest, or path mismatch.
- `Error-Hash-Mismatch`: `InstallerSha256` does not match the public `InstallerUrl`.
- `Validation-HTTP-Error`: installer URL uses plain HTTP.
- `Validation-Domain` or `Validation-Unapproved-URL`: URL is not clearly official or not discoverable from the publisher source.
- `Validation-Indirect-URL`: manifest points to an avoidable redirect when a direct official URL is available.
- `Error-Installer-Availability`: installer URL contains expired signed parameters, session-bound query values, or other dynamic data that WinGet cannot replay.
- Unofficial mirror regression: an existing package changes from the publisher's official domain to a personal GitHub mirror, new CDN, or third-party host without publisher cross-link evidence.
- `Validation-Unattended-Failed`: installer does not complete silently with declared type/switches.
- `Manifest-Installer-Validation-Error`: installer type, MSIX metadata, or `AppsAndFeaturesEntries` is inconsistent.
- `PullRequest-Error`: PR includes more than one package version or unrelated files.
- `Binary-Validation-Error`: installer fails static scan. Verify the hash, accessibility, and reported security detection. A blocking ESRP detection cannot be waived by a moderator or administrator. Resolve the detection and obtain a new validation run.

Red `Policy-*`, `Validation-Domain`, and `Validation-Executable-Error` labels require Windows Package Manager administrator review. Community moderator approval cannot waive them. `Internal-Error-*` labels can indicate service failures. Inspect the current checks and artifacts before changing evidence-backed manifest values or requesting a rerun.

## PR scope

Each PR may contain exactly one of these change shapes:

- Add the manifests for one version of one package.
- Remove the manifests for one version of one package.
- Modify the manifests for one existing version of one package.
- Add one version and remove one version of the same package, such as replacing an incorrect version directory.

Do not combine different package identifiers, unrelated versions, documentation, tooling, spelling fixes, or other repository changes in the same PR.

Compare the diff against the [package-version leaf layout](../manifest/model-and-files.md#file-set).

## Validation and publishing lifecycle

After submission, a GitHub App reports validation directly in the PR's **Checks** tab. The production app is `wingetvalidator-prod`. The current stages are PR structure, manifests, URLs, URL domains, manifest policy, catalog content, installer scans, installation, installer metadata, and `10. Validation Completed`. A historical `Azure-Pipeline-Passed` label can still appear. It does not mean that the current logs live in Azure DevOps.

Follow [Validation logs and check results](validation-logs.md) to download the current operation's artifacts. Record each relevant check's status and conclusion alongside the completion check and labels. The catalog stage also checks ARP version-range overlaps, declared dependency availability and minimum versions, and removal safety. Local schema validation cannot reproduce the live catalog.

Installation validation starts as a standard, non-elevated user. Reproduce the exact switches and elevation route in the [VM workflow](../../../analyze-winget-installer/references/workflows/vm-validation.md). For EXE routes, set `ElevationRequirement: elevationRequired` only when explicit pre-elevation is required. Omit that value for direct or ZIP-contained MSI/WiX routes under the current [elevation field policy](../manifest/defaults-and-return-codes.md#elevationrequirement). Machine scope alone does not prove an elevation requirement.

For stalled PRs, consult the repository's [moderation guidance](https://github.com/microsoft/winget-pkgs/blob/master/doc/Moderation.md). Do not ask community moderators to waive administrator-only labels. Do not comment, request a rerun, or change a PR without user authorization.

After merge, the publishing service applies the merged manifest changes to the WinGet source index. Check the publishing comment and labels before expecting clients to see the version. Merge alone does not establish publication.

## Evidence to report

When presenting a completed manifest update, report:

- Package identifier and version.
- Source type: homepage, support page, GitHub release, or other official source.
- Installer URLs, architectures, redirect-chain decision, and query-parameter stability check.
- Installer type and how it was detected.
- ARP/version evidence and any `AppsAndFeaturesEntries` choices.
- Release-note source selection, removed unrelated sections, conversion pipeline, and final `ReleaseNotesUrl`.
- Validation commands run and results.
- Any unresolved risks, such as official vanity URLs, dynamic signed URLs, blocked downloads, missing release notes, archived GitHub repositories, or suspicious source changes.

## Primary references

- [winget-pkgs authoring](https://github.com/microsoft/winget-pkgs/blob/master/doc/Authoring.md)
- [winget-pkgs policies](https://github.com/microsoft/winget-pkgs/blob/master/doc/Policies.md)
- [winget-pkgs validation stages](https://github.com/microsoft/winget-pkgs/blob/master/doc/Validation.md)
- [winget-pkgs validation failure guide](https://github.com/microsoft/winget-pkgs/blob/master/doc/ValidationFailureGuide.md)
- [WinGet manifest schema documentation](https://github.com/microsoft/winget-pkgs/tree/master/doc/manifest/schema)
