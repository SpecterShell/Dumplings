# Manifest formatting and validation

## Root and installer field priority

Author complete effective installer entries. `WinGet.Manifest` expands compatible root defaults when it reads a document set or constructs authored entries. The serializer recomputes root placement from those effective entries. Use [logical field locations](model-and-files.md#logical-field-locations) and avoid moving YAML keys by hand.

- A non-empty installer scalar overrides the same root scalar. Common values move to root only when every installer has the same value and none omits it.
- The priority rule applies recursively to scalar leaves inside dictionaries. A root `InstallerSwitches.Silent` can coexist with an installer-specific `Custom` or overridden `Silent` leaf.
- Arrays do not merge. A different installer-level array replaces the root array as a whole. Never combine `InstallModes`, `UnsupportedOSArchitectures`, `ExpectedReturnCodes`, or dependencies element by element.
- Dual-scope entries require complete installer-level `Scope` and scope-specific switch leaves. Never put `Scope: machine` at root when one installer entry is user scope.
- Let the serializer order properties from the selected schema. Use [shared content and YAML helpers](../../../use-dumplings-functions/references/content-data.md) for general YAML manipulation.

## Shared installer defaults

Apply [defaults and return codes](defaults-and-return-codes.md) and the [installer locale rules](installer-fields.md#installer-file) to each route before serialization. The optimizer is not a substitute for selecting the right commands or proving that an EXE wrapper's children run unattended.

## Output checklist

Before claiming the manifest is ready:

- The source is official and cross-referenced.
- All installer hashes match downloaded files.
- Installer URLs are stable across refreshes or intentionally use a stable official redirect URL.
- Manifest path splits every `PackageIdentifier` component into its own directory and ends with the exact `PackageVersion`.
- Every file begins with the exact fixed two-line header for its `ManifestType`.
- Every schema URL is versioned, matches `ManifestVersion`, and uses the configured authoring revision consistently across the manifest set.
- Required fields exist in all files.
- Installer type and architecture match evidence.
- Every verified independent full-installer family is represented, including both NSIS and WiX when available. Follow [artifact selection](../package/artifact-selection.md#include-independent-installer-families) for exclusions and equivalent EXE/MSI wrappers.
- Version and ARP mapping will not cause upgrade loops.
- Install modes, elevation, success codes, expected return codes, and release date are backed by recorded evidence.
- No third-party URLs are used.
- No host execution of unknown installers occurred.
- [Mandatory VM validation](../../../analyze-winget-installer/references/workflows/vm-validation.md) is complete for every distinct installer route, including those with resolved static metadata.
- Every applicable installer and locale field was considered; optional fields were not omitted merely because the first source lacked them.
- Additional locales omit `PackageName` unless a distinct localized ARP name satisfies the [identity rules](../locale/identity.md#packagename).
- `UnsupportedOSArchitectures` is absent.
- Known default switches, including NSIS `/S`, are not redundantly authored.
- Every MSI/WiX entry has had its install-location property checked. Verified non-default switches are present and quoted, while omissions have a recorded default, unsupported, or unresolved reason.
- The complete manifest set has passed through logical-model serialization after authoring; isolated drafts have passed through `Format-WinGetManifest`.

## Iterative formatting and final validation

Use the complete model during each revision. Serialization applies cross-document cleanup, compaction and schema ordering. It neither writes files nor validates the result. Use [`Save-WinGetManifest`](model-and-files.md#authoring-api) to validate and replace a working leaf; use the offline validator to review a saved set.

```powershell
$Validation = Get-WinGetManifestValidationResult -Path $ManifestDirectory
$Validation.Diagnostics
Test-WinGetManifest -Path $ManifestDirectory -PassThru
```

`Get-WinGetManifestValidationResult` accepts `-Path` or an in-memory `-Manifest`. It provides diagnostics, runtime-expanded effective installers, and dependency evidence when the documents can be projected. `Test-WinGetManifest` accepts a path only. It throws on errors and returns the result on success only with `-PassThru`. Neither command runs installers or checks live source-index dependencies, catalog correlations, or upstream installer scans.

`-ErrorOnWarning` deliberately turns every warning into a blocking result. Do not use it as the ordinary save mode for a reviewed family-specific exception. For example, a Chromium mini-installer can be intentionally silent without manifest `InstallerSwitches`, while schema-only validation sees only a generic `InstallerType: exe` and reports `ExeInstallerMissingSilentSwitches`. Record the static Chromium-family evidence, run normal validation, review that warning explicitly, and reserve `-ErrorOnWarning` for manifest sets expected to have no accepted warnings.

For an isolated manifest dictionary, `Format-WinGetManifest` remains available as a non-destructive formatter. It preserves authored metadata and does not apply the optimizer's removal of common `InstallerLocale` values or redundant ARP fields.

Use `Read-WinGetManifest` for a local path or `ConvertFrom-WinGetManifestYaml` for a content bundle. `ConvertTo-WinGetManifestDocumentSet` returns ordered dictionaries, while `ConvertTo-WinGetManifestYaml` returns YAML strings under `Version`, `Installer` and the locale-tagged `Locale` dictionary. Singleton input serializes as a multi-file set. Runtime default switches and return codes are validation evidence; keep them out of the logical model.
