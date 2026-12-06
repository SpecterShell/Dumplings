# InstallForge workflow

## When to use

Use this workflow when structural analysis identifies an InstallForge setup. Current InstallForge builders are published through the [InstallForge release repository](https://github.com/soner-boztas/installforge/releases). Older builders are available only from archived InstallForge download endpoints.

## Detection

`Test-InstallForge` requires a valid PE, a compiled configuration with a nonempty `Appname`, and a successful layout probe. A valid configuration can pass without a usable payload; check `PayloadRoute` and `InstallForge.Extraction.PayloadMissing` before promising extraction. A malformed marked GZip/TAR can fail the probe outright. Product strings alone are insufficient.

<a id="binary-structure"></a>
<a id="static-parsing"></a>

## Static analysis

<a id="1-parse-once-and-confirm-the-route"></a>

### Parse once and confirm the route

Use [InstallForge internals](../../internals/installforge/overview.md#binary-structure) for container and operation-table details.

```powershell
# Select Installer.InstallForge in the plugin preset before running this example.
$Info = Get-InstallForgeInfo -Path $InstallerPath
$Info | Select-Object FormatGeneration, ContainerRoute, DisplayName, DisplayVersion, Publisher, ProductCode, Scope, DefaultInstallLocation, RegistryView, Architecture, Diagnostics
```

`ContainerRoute` identifies the configuration family (`CabinetZip` or `Resource7z`). Use `PayloadRoute` for the actual ZIP, GZip/TAR, or 7z payload. A label ending in `Zip` or `7z` does not prove payload availability.

<a id="3-review-compiled-system-effects"></a>

### Review compiled system effects

```powershell
$Info.RegistryWrites
$Info.RegistryAssociationInfo
$Info.Protocols
$Info.FileExtensions
$Info.Shortcuts
$Info.Variables
$Info.Commands
$Info.Requirements
$Info.GeneratedUninstallerEntry
```

Registry-backed custom variables remain unresolved even when a default is compiled in. Do not promote those expressions into ARP, association, shortcut, or command claims. Inspect `HasUnresolvedRuntimeValue` and `UnresolvedProperties` where returned. A compiled command is an operation record only and does not act as a validation result. See [metadata projection](../../internals/installforge/overview.md#metadata-projection).

<a id="4-extract-files-only-when-needed"></a>

### Extract files only when needed

```powershell
[IO.FileInfo[]]$Files = Expand-InstallForgeInstaller -Path $InstallerPath -DestinationPath $DestinationPath -CollisionAction Rename
$Files | Select-Object FullName, Length
```

The extractor returns written `FileInfo` objects. Omit `-Name` for all payload files except `empty.empty`, or select a decoded path or wildcard. It cannot extract missing payloads or the configuration archive. A matching `GeneratedUninstallerEntry` is an ordinary payload file; legacy uninstallers generated at install time are not reconstructed. Use a fresh output directory and do not assume rollback after a late error. See [extraction and safety](../../internals/installforge/overview.md#extraction-and-safety).

## Manifest shape

For an artifact with verified x86 payload architecture, the interactive-only shape is:

```yaml
Installers:
- Architecture: x86
  InstallerType: exe # InstallForge
  InstallerUrl: https://example.com/Product-1.2.3.exe
  InstallerSha256: <SHA256>
  InstallModes:
  - interactive
```

## WinGet defaults and overrides

<a id="5-apply-the-installability-decision"></a>

### Apply the installability decision

Generic EXE has no InstallForge defaults. Treat `InstallForge.Installability.InteractiveOnly` as blocking for unattended authoring unless a separate artifact or wrapper has independent unattended evidence. Controlled 1.6.1 stayed interactive under `/S` and `/silent`. Builder CLI options such as `-i`, `-o`, and `--quiet` compile setups; they do not install them. Use the [wrapper workflow](../../workflows/wrapper-installers.md) for publisher-specific launchers.

## Apps & Features

<a id="2-review-apps--features-evidence"></a>

### Review Apps & Features evidence

```powershell
$Info.AppsAndFeaturesEntries
$Info.AppsAndFeaturesEvidence
$Info.RegistryWrites | Where-Object Key -Match '\\Uninstall\\'
```

For verified modern media, the built-in uninstaller writes an HKLM entry whose key name and ProductCode equal `Appname`. `AppsAndFeaturesEntries` contains only WinGet schema fields; `AppsAndFeaturesEvidence` retains uninstall commands, icon, install location, registry view, and other raw values. Legacy 1.2.2 media packages an uninstaller but writes no ARP row. Verified 1.2.6.2 and 1.3.2 runtimes use `Appname` as ProductCode in HKLM's 32-bit view. Inspect `LegacyArpRuntimeSupport` because dispatch follows runtime code evidence (never a version-string assumption).

For the controlled 1.6.1 fixture, the registry strings `UninstallString` and default `DisplayIcon` omit `.exe` when the configured uninstaller name omits it, even though the installed executable has that suffix. See the [observed ARP tuple](../../internals/installforge/overview.md#modern-apps-and-features-behavior) and the [WinGet matching model](../../workflows/installed-state.md#winget-matching-model).

The `Uninstaller_VW` compiled field selects the 32-bit or 64-bit built-in uninstall registry view. A configured custom registry table may add separate uninstall entries. The observed table writes strings only, so a custom `SystemComponent="1"` remains visible; controlled `winget list` validation confirms this behavior. Custom HKLM rows from the x86 runtime use the 32-bit view, while HKCU rows are view-shared. Inspect `AppsAndFeaturesEvidence` when more than one row is present.

## Scope and architecture

Do not infer scope from `InstallDir`. Controlled modern media wrote the built-in row to HKLM even with a destination below LocalAppData. The parser can suggest machine scope from built-in registration or `requireAdministrator`; the latter is launch-elevation evidence only and does not prove the final uninstall hive or unattended elevation behavior.

Prefer a complete single-architecture result from the configured main executable or the bounded payload EXE set. A mixed or incomplete analysis leaves the scalar unresolved. If the parser falls back to `SetupArchitectureInfo` because no payload EXEs were available, treat that as stub evidence only. Inspect `PayloadAnalysisRoute` and `PayloadArchitectureComplete` before using `Architecture` or dependency results.

<a id="validation-notes"></a>

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for every distinct installer route before submission. For InstallForge, check that a claimed unattended wrapper completes without the wizard, and verify custom variable values and shortcut scope when the project uses them. Controlled 1.3.2 and 1.6.1 runs returned `0` after cancellation from the welcome page, so a zero exit is insufficient without the installed-state delta.

## Known examples

The official InstallForge 1.5.0, 1.6.0, and 1.6.1 release installers use the modern resource/7z route. Archived 1.4.2 and 1.4.4 builder installers use the resource-configuration plus GZip/TAR transition route. Archived InstallForge 1.2.2, 1.2.6.2, 1.2.7, 1.2.9.2, and 1.3.2 builder installers use the legacy CAB/ZIP route.

### Source references

- [InstallForge release repository](https://github.com/soner-boztas/installforge/releases)
- [InstallForge documentation](https://installforge.net/docs/)
- [InstallForge release notes](https://installforge.net/docs/release-notes/)
- [InstallForge CLI builder](https://installforge.net/docs/using-installforge/command-line-interface/)
- [InstallForge predefined constants](https://installforge.net/docs/getting-started/predefined-constants/)
- [InstallForge custom variables](https://installforge.net/docs/how-tos/using-custom-variables/)
- [Archived ForgeSoft InstallForge setup captures](https://web.archive.org/web/*/http://download.forgesoft.net:80/?i=IFSetup)
- [Archived InstallForge setup captures](https://web.archive.org/web/*/https://installforge.net/downloads/?i=IFSetup)
