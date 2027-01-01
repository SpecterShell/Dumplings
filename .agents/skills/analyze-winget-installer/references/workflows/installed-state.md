# Installed-state and association workflow

Use installed-state evidence to determine what WinGet will match after installation and which protocol or file-extension associations are safe to place in a manifest.

## ARP collection

Scan all three uninstall locations:

```text
HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\
HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\
HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Uninstall\
```

WinGet ignores entries without a string `DisplayName` and entries with `SystemComponent=1`. Preserve hidden entries as wrapper/MSI evidence, but do not treat them as visible Apps & Features entries. WinGet classifies an entry as MSI when `WindowsInstaller=1`. Otherwise it is an EXE-style entry unless WinGet itself registered a portable package.

HKLM normally indicates machine scope and HKCU normally indicates user scope. MSI is exceptional: its visible ARP entry can be in HKLM despite per-user installation behavior. Use MSI properties and `Installer\UserData` evidence as supporting scope evidence. Never infer installed architecture from `WOW6432Node`.

Select `WinGet.Inventory` to collect ARP and AppX/MSIX installed entries:

```powershell
# Select WinGet.Inventory in the plugin preset before running this example.
$Entries = Get-WinGetInstalledEntry -IncludeSystemComponent
$Delta = Compare-WinGetInstalledEntrySnapshot -Before $Before -After $After
```

For MSI user-data context:

```powershell
Resolve-MsiARPInstallContext -ProductCode '{PRODUCT-CODE}'
```

`S-1-5-18` is machine-context evidence, the current user SID is current-user evidence, and another SID indicates another user's registration. WinGet does not currently use this additional context for matching.

## WinGet matching model

WinGet correlates manifests with installed entries through exact keys and normalized name/publisher evidence:

- `ProductCode` matches the ARP uninstall key.
- `UpgradeCode` expands to products registered for that MSI upgrade code. In `winget-cli` (`ARPHelper.cpp`), `UpgradeCodes` are queried **only** for ARP entries with `WindowsInstaller=1` (`InstalledType = Msi`); EXE-style ARP entries never produce an installed `UpgradeCode`, so do not attach a hidden MSI's `UpgradeCode` to an `AppsAndFeaturesEntries` item with `InstallerType: exe`.
- `PackageFamilyName` matches AppX/MSIX packages.
- Normalized `DisplayName`/`PackageName` plus `Publisher` provides fallback identity.

`Publisher` is not required in every ARP entry. If absent, WinGet can still match through ProductCode, UpgradeCode, or PackageFamilyName. A default-locale publisher does not manufacture missing registry evidence.

Use [source-index lookup](../../../author-winget-manifest/references/package/source-index-lookup.md) when an observed uninstall key might already belong to a published package. The available-package catalog and the VM's installed inventory are separate evidence sources. Shared ProductCodes require manifest review before declaring a duplicate.

Check a manifest against collected entries:

```powershell
$Manifest = Read-WinGetManifest -Path C:\Path\To\ManifestDirectory

Find-WinGetManifestInstalledEntryMatch -Manifest $Manifest -InstalledEntry $Entries
```

For new packages, keep installer-level `ProductCode` when useful but do not duplicate it inside `AppsAndFeaturesEntries`. Put evidenced localized ARP names and publishers in the corresponding locale manifests. Retain them in Apps & Features only when that locale manifest does not exist. For a sole Apps & Features entry, independently remove a repeated ProductCode, a `DisplayName` or `Publisher` whose WinGet-normalized value equals the corresponding field in the default or any additional locale manifest, and an `InstallerType` equal to the effective installer type, including a ZIP's nested type. Delete the entry if no mismatch evidence remains. Add an Apps & Features entry only when visible ARP type, name, publisher, or display version differs materially from what WinGet derives from the complete manifest set.

## Protocol and file-extension evidence

Static parser evidence is preferred. Format parsers return literal registry writes and normalized association information through their main `Get-*Info` result. Call the parser once and reuse the result.

Dynamic registration can appear under:

- `HKLM\Software\Classes` or `HKCU\Software\Classes`.
- `HKLM\Software\RegisteredApplications` or `HKCU\Software\RegisteredApplications`, pointing to `Capabilities\FileAssociations` and `Capabilities\URLAssociations`.
- AppX/MSIX manifest extension declarations.

A protocol requires a literal scheme name, registration evidence such as `URL Protocol`, and an open command or package declaration. A file extension requires a literal extension and ProgID/capability evidence. Preserve the ProgID, command, icon, hive, registry view, and source path so another agent can audit the conclusion.

Many applications register associations only on first run. Compare these phases separately:

1. Before installation to after installation.
2. After installation to after first application run.

Ignore `UserChoice`, Explorer caches, recent-file state, and ambient shell changes. Do not add a protocol or extension merely because its text appears in a binary.

Although `Protocols` and `FileExtensions` are not currently indexed like `Commands`, include them when literal evidence exists because they document package behavior and may become useful to clients later.

## Command and PATH evidence

The VM collector snapshots user and machine PATH entries as `EnvironmentPaths`. Comparison emits added, modified, and removed `EnvironmentPathChanges`. Each entry records its original and expanded path, scope, existence, ordinal, and top-level command candidates. A modified entry can reflect newly installed commands in a directory that was already on PATH. Verify the intended CLI entry points from a fresh shell. Add only commands users are expected to type. Exclude GUI applications, uninstallers, update helpers, diagnostics, crash dump utilities, and framework-provided implementation commands such as .NET's `createdump`.

`Commands` is indexed as package-search metadata for every installer type. WinGet aggregates it into the Commands table, and command-not-found integrations can query that field to recommend a package for an unknown command. This indexing behavior is separate from installation behavior: non-portable installers do not receive renamed files or aliases from `Commands`.

Portable installation has additional semantics. A direct `InstallerType: portable` entry may contain at most one command. WinGet uses that value as the installed executable name and portable link alias. A ZIP with `NestedInstallerType: portable` uses `NestedInstallerFiles[].PortableCommandAlias` for each exposed binary instead, while its `Commands` values remain searchable index metadata. See [Installer fields](../../../author-winget-manifest/references/manifest/installer-fields.md#commands-and-portable-command-aliases) for authoring rules.

## Dynamic evidence script

Use the staged scripts documented in [VM validation](vm-validation.md). Their comparison output separates:

- Visible ARP changes.
- Hidden or incomplete ARP changes.
- Protocol changes.
- File-extension changes.
- User and machine PATH changes with observed command candidates.

Every change includes `Before` and `After` objects with stable registry identities. Treat each change as raw evidence: verify that its command resolves to the installed application and is not an unrelated dependency or runtime registration before adding it to the manifest.

## Failure patterns

- Outer EXE classified as MSI because it embeds an MSI: classify by the visible ARP entry, ignoring the payload container.
- Hidden MSI plus visible custom EXE entry: retain both as evidence and model the visible EXE entry.
- Version included in `DisplayName`: do not add redundant `AppsAndFeaturesEntries.DisplayName` when WinGet normalization already removes the version and matching remains stable.
- Protocol registered only after first run: record it from the second delta and label the phase.
- Architecture inferred from registry view: reject the inference and inspect installed binaries or package metadata.

## Source trace

The helper behavior follows winget-cli's installed source, ARP correlation, manifest comparator, and AppX inventory implementations in [microsoft/winget-cli](https://github.com/microsoft/winget-cli). Dumplings keeps provider-neutral registry collection in `Plugins/WinGet.Inventory/Libraries/Infrastructure/ARP.psm1`, shared registry evidence and the unified inspection contract in `Plugins/Installer.Toolkit/Libraries/Infrastructure/InstallerEvidence.psm1` and `Plugins/Installer.Toolkit/Libraries/Infrastructure/InstallerInspectionContract.psm1`, family-agnostic ARP manifest projection in `Plugins/WinGet.Analysis/Libraries/WinGet/WinGetArpPipeline.psm1`, and WinGet normalization and matching in `Plugins/WinGet.Inventory/Libraries/WinGet/WinGetMatching.psm1`, all relative to `Modules/Dumplings.Plugins`.
