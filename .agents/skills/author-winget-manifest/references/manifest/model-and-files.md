# Manifest model and files

## Inputs

Use this reference as soon as source discovery establishes a stable package identity and release. Create the first valid working manifest when `PackageIdentifier`, `PackageVersion`, `DefaultLocale`, the minimum required default-locale fields, and at least one installer's URL, SHA256, architecture, and type are known. Treat the remaining evidence below as incremental enrichment. None of it is a prerequisite for creating files.

Expected inputs:

- Package identifier and existing manifest path, if any.
- Official `PackageUrl`, `PublisherUrl`, support URL, privacy URL, license URL, and release notes URL.
- Installer URLs, redirect chains, query-parameter stability, architectures, hashes, file sizes, signatures, and installer technology.
- Version evidence from upstream release metadata and installed ARP metadata.
- MSI/MSIX/ProductCode/UpgradeCode/PackageFamilyName where applicable.
- Silent install behavior, supported install modes, process exit codes, elevation behavior, dependencies, commands, protocols, and file extensions.
- Release-date evidence from the release source or installer HTTP response.

## File set

Create multi-file manifests:

- `<PackageIdentifier>.yaml` with `ManifestType: version`
- `<PackageIdentifier>.installer.yaml` with `ManifestType: installer`
- `<PackageIdentifier>.locale.<default-locale>.yaml` with `ManifestType: defaultLocale`
- `<PackageIdentifier>.locale.<locale>.yaml` with `ManifestType: locale` for each optional additional locale that has reliable localized metadata.

The version filename has no manifest-type suffix. Use `<PackageIdentifier>.yaml`, never `<PackageIdentifier>.version.yaml`. The default locale uses the same `.locale.<locale>.yaml` pattern as other locales. Its `ManifestType` distinguishes it. See [`Manifest-Path-Error` guidance](https://github.com/microsoft/winget-pkgs/blob/master/doc/ValidationFailureGuide.md#manifest-path-error).

Build the directory hierarchy by splitting `PackageIdentifier` at every dot. Preserve each component's casing and place it in its own directory. Thus, `Google.Chrome.Canary` belongs in `manifests/g/Google/Chrome/Canary/<PackageVersion>/`. Neither `manifests/g/Google.Chrome.Canary/` nor `manifests/g/Google/Chrome.Canary/` is a valid identifier hierarchy. The final directory is the exact `PackageVersion`, so dots are valid there.

`Get-WinGetAuthoringManifestVersion` uses explicit `-ManifestVersion` first, then the loaded `WinGetManifestVersion` preference from `Preference.yaml`, then [the manifest owner's configuration](../../../../../Modules/Dumplings.Plugins/Plugins/WinGet.Manifest/Assets/Data/Configuration.psd1). Task generation passes a task `Config.yaml` value of `WinGetManifestVersion` ahead of the preference when no per-operation override is supplied. An invalid explicit or configured authoring version fails immediately without falling back. The preset selects `WinGet.Manifest` as a command owner without configuring it as a schema service. An opt-in `WinGet.Publication` instance can pass its own explicit authoring version for that publication operation.

Resolve the authoring revision once and use it for every document. `winget-pkgs` currently requires `ManifestVersion: 1.28.0` on every pull request, so author every new or updated manifest at the configured authoring revision (`Get-WinGetAuthoringManifestVersion`, currently `1.28.0`) instead of keeping an older schema revision from a previous version. Reading and validation still use the input's declared revision and, where applicable, the supported schema floor; serializing an already-loaded model keeps its declared `ManifestVersion` until explicitly updated.

## Working manifest lifecycle

Create the target version leaf early. For a new package, initialize the logical model and save its minimal valid version, installer, and default-locale documents. For an update, read the latest model, choose the authoring schema and update the package version and installer coordinates before saving the new leaf. Use the package target and `/ManifestVersion` to change the schema revision on a manually edited model.

Keep one working manifest set as the source of truth. After a download or parser proves installer metadata, apply it and save. After an official page proves locale, legal, release-note, or documentation fields, apply them and save. After VM validation proves scope, switches, ARP identity, exit codes, or first-run associations, apply them and save. Inspect the diff after each milestone so a later formatter or optimizer change is associated with the evidence that caused it.

Do not keep completed field values only in chat, scratch variables, or a final checklist while the manifest remains stale. Store raw evidence under `Sandbox/Evidence` and apply each proven field to the working YAML and logical model. Omit unresolved optional fields until evidence arrives. If a required field is still unresolved, keep the pre-manifest evidence under `Sandbox/Evidence/.../manifest` and create the valid working set immediately after that blocker is resolved.

## Logical field locations

The logical model holds package identity, installer data, and localization.

- `PackageIdentifier`, `PackageVersion`, `Channel`, `Moniker`, and `ManifestVersion` are model-level fields. `Channel` serializes to the installer document and `Moniker` to the default locale. Edit the latter with `Set-WinGetManifestValue -Target Package -Path '/Moniker'` on the model and omit it from `DefaultLocalization`.
- `InstallerDefaults` contains fields legal at the installer-manifest root. `Installers` contains effective authored entries after those defaults are applied. Arrays remain atomic, while dictionary leaves inherit recursively.
- `DefaultLocalization` contains default-locale fields other than promoted model fields such as `Moniker`. `Localizations` contains additional locale dictionaries.

`New-WinGetManifest -InstallerDefaults` applies the supplied defaults to compatible effective installer entries before validation and serialization. With `Set-WinGetManifestValue -Target Package`, direct installer-root paths such as `/AppsAndFeaturesEntries`, `/Protocols`, or `/ReleaseDate` are routed through `InstallerDefaults` and applied across compatible installers. Use `-Target Installer` for one installer and `-Target Locale` for localized fields. Unknown package paths cause a terminating error.

## Authoring API

For programmatic authoring, select `WinGet.Authoring` through [Load Dumplings plugins](../../../use-dumplings-functions/references/plugin-loading.md). Work with the logical manifest model:

```powershell
$DefaultLocalization = [ordered]@{ PackageLocale = 'en-US'; Publisher = 'Vendor'; PackageName = 'Package'; License = 'Proprietary'; ShortDescription = 'Package description.' }
$ManifestVersion = Get-WinGetAuthoringManifestVersion
$Suggestion = Get-WinGetInstallerManifestSuggestion -InstallerUrl https://downloads.example.test/setup.exe -InstallerPath C:\Installers\setup.exe -PackageVersion 1.2.3 -ManifestVersion $ManifestVersion
if ($Suggestion.HasBlockingDiagnostics) { throw (($Suggestion.Diagnostics | Where-Object IsBlocking).Message -join "`n") }
$Manifest = New-WinGetManifest -PackageIdentifier Vendor.Package -PackageVersion 1.2.3 -DefaultLocalization $DefaultLocalization -Installer $Suggestion.Installers -ManifestVersion $ManifestVersion
Save-WinGetManifest -Manifest $Manifest -Path C:\winget-pkgs\manifests\v\Vendor\Package\1.2.3
```

The suggestion command can download when `-InstallerPath` is omitted. With a local path, confirm the bytes came from the authored public URL. Retain the returned model from each mutation and save evidence-backed revisions to the same version leaf.

`New-WinGetManifest` constructs the complete logical model. `-DefaultLocalization` takes the full default-locale dictionary; do not pass a locale tag string. `-Installer` accepts one or more complete effective installer dictionaries, and `-Localization` accepts additional locale dictionaries. The function has no `-Target`, `-PackageLocale`, or `-ManifestType` parameter. Target selectors belong to the focused mutation functions, while serialization derives each physical manifest type from the logical model.

- Call `Get-WinGetInstallerManifestSuggestion` once per physical installer and reuse its `Installers` and `Analysis` output. Do not follow it with individual `Read-*` parser calls.
- Treat `HasBlockingDiagnostics` as a hard stop and inspect the matching `Diagnostics`. `Suggestions` are not authored automatically because their evidence is heuristic, ambiguous, first-run-only, or requires VM validation. Review them manually.
- Use `Add-WinGetManifestInstaller`, `Set-WinGetManifestInstaller`, and `Remove-WinGetManifestInstaller` for effective installer entries. Exact-match selectors must identify one entry.
- Use `Add-WinGetManifestLocale`, `Set-WinGetManifestLocale`, and `Remove-WinGetManifestLocale` for locale dictionaries. Locale tags match case-insensitively and the default locale cannot be removed.
- Use `Set-WinGetManifestValue` and `Remove-WinGetManifestValue` for focused RFC 6901 property paths. Numeric segments traverse existing array items, so `/AppsAndFeaturesEntries/0/DisplayName` addresses the first entry. Arrays do not merge, and adding or removing an array item requires replacing the parent array.
- Use exported `ConvertTo-WinGetAuthoringDictionary` when a `PSCustomObject` must become a detached ordered dictionary. Existing ordered dictionaries and other `IDictionary` values can be passed directly.
- `WinGet.Authoring` owns model mutations and `Save-WinGetManifest`. Save optimizes a copy, validates it and the staged documents, then replaces the complete leaf with rollback on a failed replacement. It checks the package hierarchy under `manifests` and rejects unrelated files or nested directories in the destination. Use `-WhatIf` to preview a save and `-PassThru` for its result. In-memory mutations return a model; they do not write it.
- [`Utilities/WinGetManifest.ps1`](../../../../../Modules/Dumplings.Plugins/Utilities/WinGetManifest.ps1) in the plugin checkout exposes the authoring operations, `validate`, and `show` using the selected composition. It does not submit manifests, execute installers, or replace VM validation.

`WinGet.Manifest` owns reading, optimization, serialization, and offline validation. `WinGet.Update` projects task installer and locale entries onto a baseline model; it does not publish manifests. `WinGet.Repository` owns the root preset's local and GitHub file commands. The [opt-in repository and publication services](../submission/workflow.md#repository-and-publication-services) do not change the model contract.

## Fixed headers

Every manifest must start with exactly two comment lines followed by one blank line. Keep the first line fixed, and select the second line from the manifest type. Do not add a YamlCreate version, debug value, timestamp, agent name, or other generated text to this header.

The serializer writes `# Created with YamlCreate.ps1 Dumplings Mod`, then the YAML language server directive with the URL for that document. For an isolated header, derive its URL with `Get-WinGetManifestSchemaUrl -ManifestType $ManifestType -ManifestVersion $ManifestVersion`. The schema family is `version`, `installer`, `defaultLocale`, or `locale`. Do not use `latest` or `preview` in an authored header.

## Version file

Set:

- `PackageIdentifier`: exact casing and segments matching the manifest path. For a new package, follow [Define The Package Identifier](../package/identity.md#define-the-package-identifier) before creating the directory tree.
- `PackageVersion`: normally the installed ARP version or the version that best prevents upgrade loops.
- `DefaultLocale`: the evidence-backed BCP-47 locale of the default-locale manifest. It must exactly match that manifest's `PackageLocale`. Choose its region through the [regional locale workflow](../locale/model.md#regional-locale-selection). Do not default English to `en-US` or another language to its most common country.
- `ManifestVersion`: the configured authoring revision used by the schema headers.

If upstream marketing version and ARP `DisplayVersion` differ on a new package (for example, a 4-part MSI version such as `4.0.0.0`, or a `v`-prefixed version such as `v1.115.0`), promote the installed ARP `DisplayVersion` to `PackageVersion` and omit `AppsAndFeaturesEntries.DisplayVersion`. Only retain `AppsAndFeaturesEntries.DisplayVersion` when the ARP value is missing, unsortable, or contains marketing text that cannot serve as `PackageVersion`.

## Default locale file

Author the default-locale manifest and any additional locale manifests according to [Locale manifest model](../locale/model.md). That reference defines every locale field, its evidence sources, localization inheritance, and the winget-pkgs conventions used by this project.
