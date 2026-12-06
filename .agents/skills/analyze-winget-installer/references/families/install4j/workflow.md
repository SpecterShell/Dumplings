# install4j workflow

## When to use

Use `InstallerType: exe # install4j` when static evidence identifies an install4j launcher. WinGet does not have a dedicated install4j type.

Switch documentation: [install4j installer options](https://www.ej-technologies.com/resources/install4j/help/doc/installers/options.html).

## Detection

Start with `Get-Install4jFormatInfo` to distinguish evidence of the family from a selected descriptor:

```powershell
$Format = Get-Install4jFormatInfo -Path $InstallerFile
$Format | Select-Object IsInstall4j, IsSupported, FormatGeneration, BuilderVersion, BuilderBuild, MediaType, Architecture, Marker, LauncherRoute, StartupFileRoute, ContentTableRoute, PayloadRoute, ConfigRoute, IsFallback, Diagnostics
```

`Test-Install4jInstaller` is a permissive metadata probe: a standalone configuration or bounded string evidence can pass. The [structural plugin probe](../../internals/install4j/parser-implementation.md#detection-order) requires a valid PE and a parsed launcher or ContentCollector table. `IsSupported` means a descriptor was selected; it does not mean application content has been decoded. An explicit builder version in validated `i4jparams.conf` can route a markerless launcher; it does not override an incompatible marker.

## Static analysis

See [install4j internals](../../internals/install4j/overview.md) for the route and payload details.

### Parse metadata and extract payload evidence

```powershell
$Info = Get-Install4jInfo -Path $InstallerFile
$Info.FormatGeneration
$Info.BuilderVersion
$Info.Marker
$Info.LauncherRoute
$Info.PayloadRoute
$Info.ConfigRoute
$Info.ProductCode
$Info.DisplayVersion
$Info.DisplayName
$Info.Publisher
$Info.WritesAppsAndFeaturesEntry
$Info.Scope
$Info.SupportedScopes
$Info.ScopeEvidence
$Info.Diagnostics
$Info.LauncherConfiguration.Entries
$Info.Config.Source

[string]$ConfigDirectory = Expand-Install4jInstaller -Path $InstallerFile -Name 'i4jparams.conf' -CollisionAction Rename
Get-ChildItem -Path $ConfigDirectory -Recurse -Filter 'i4jparams.conf'
[string]$ExpandedDirectory = Expand-Install4jInstaller -Path $InstallerFile -Name '*.exe' -CollisionAction Rename
Get-ChildItem -Path $ExpandedDirectory -Recurse -File
```

Reuse the `Get-Install4jInfo` result. `Expand-Install4jInstaller` returns the destination directory as a string, including when it chooses a temporary-named directory. That directory is caller output and is left in place. Without a descriptor, a validated table can still supply direct files but not nested payload decoding. Extraction is not transactional. See [limits and scratch handling](../../internals/install4j/parser-implementation.md#limits-and-gaps).

### Validate missing configuration and runtime fallbacks

Use incomplete configuration, future-generation fallback, and external payload diagnostics to choose what to inspect during mandatory validation. Use the [wrapper workflow](../../workflows/wrapper-installers.md) for download and child execution.

## Manifest shape

```yaml
Installers:
- Architecture: x64
  InstallerType: exe # install4j
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  InstallModes:
  - interactive
  - silent
  - silentWithProgress
  InstallerSwitches:
    Silent: -q -Dinstall4j.suppressUnattendedReboot=true
    SilentWithProgress: -q -splash "" -Dinstall4j.suppressUnattendedReboot=true
    InstallLocation: -dir "<INSTALLPATH>"
    Log: -Dinstall4j.log="<LOGPATH>"
  ProductCode: <ApplicationId>
```

Confirm package-specific unattended behavior before retaining these family defaults.

## WinGet defaults and overrides

WinGet supplies no family-specific switches for generic `InstallerType: exe`. Treat the install4j snippet as a complete family-specific override and verify it against the current launcher. Explicitly specify the supported `InstallModes`. Keep reboot suppression in both silent values and omit any switch field the launcher does not support.

## Apps & Features

### Determine whether install4j writes ARP

The standard `RegisterAddRemoveAction` registers:

```text
Software\Microsoft\Windows\CurrentVersion\Uninstall\<ApplicationId>
```

Check `WritesAppsAndFeaturesEntry` for the standard action or catalogued generation-3 registration evidence. Treat an application ID without that evidence as a candidate. Use the [WinGet matching model](../../workflows/installed-state.md#winget-matching-model) for the confirmed row.

## Scope and architecture

### Determine privilege-dependent scope and payload architecture

The standard register action can fall back to HKCU when HKLM is not writable. Inspect `RequestPrivilegesAction` and its failure policy: a user-directory fallback is not a scope selector. Use PE machine evidence to distinguish x64 from ARM64 when the config says only `bitness="64"`; see the [architecture coverage](../../internals/install4j/parser-implementation.md#implementation-parity).

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for every distinct installer route before submission. For install4j, exercise configured privilege fallback and confirm splash suppression, reboot suppression, and conditional ARP registration.

## Known examples

- `ZAP.ZAP`
- `Qoppa.PDFStudio`
- `CMU.Alice.3`
- `AsciidocFX.AsciidocFX`
- `PortSwigger.BurpSuite`
- `ej-technologies.exe4j`
- `ej-technologies.install4j`
- `ej-technologies.JProfiler`
- `ej-technologies.perfino`
- `PBH-BTN.PeerBanHelper`
- `Liquibase.Liquibase`
- `SmartBear.ReadyAPI`
- `SmartBear.ReadyAPILoadUIAgent`
- `SmartBear.ReadyAPITestEngine`
- `SmartBear.ReadyAPIVirtServer`
- `SmartBear.SoapUI`
- `QIAGEN.CLCGenomicsWorkbench`
- `QIAGEN.CLCMainWorkbench`
- `QIAGEN.CLCNetworkLicenseManager`
- `QIAGEN.CLCServerCommandLineTools`
- `Ringler.SnapformViewer`
- `OpenAudible.OpenAudible`
- `Ringler.SnapTaxForm685`
- `Fortra.GoAnywhereOpenPGPStudio`
- `SyncROSoft.OxygenJSONEditor`
- `SyncROSoft.OxygenPDFChemistry`
- `SyncROSoft.OxygenXMLAuthor`
- `SyncROSoft.OxygenXMLDeveloper`
- `SyncROSoft.OxygenXMLEditor`
- `3TSoftwareLabs.Studio3T`
- `VisualParadigm.VisualParadigm`

### Source references

- [install4j editions](https://www.ej-technologies.com/install4j/editions)
- [install4j change log](https://www.ej-technologies.com/install4j/changelog)
- [install4j media files](https://www.ej-technologies.com/resources/install4j/help/doc/concepts/mediaFiles.html)
- [install4j launcher concepts](https://www.ej-technologies.com/resources/install4j/help/doc/concepts/launchers.html)
- [install4j installer options](https://www.ej-technologies.com/resources/install4j/help/doc/installers/options.html)
