# InstallAnywhere workflow

## When to use

Use `InstallerType: exe` when the selected artifact is an InstallAnywhere launcher. WinGet has no separate InstallAnywhere installer type.

## Detection

Strings such as `InstallAnywhere`, `lax.nl.current.vm`, and `com.zerog` are routing hints. The family probe requires a validated embedded ZIP and readable `InstallScript.iap_xml` with `InstallerInfoData`. See [InstallAnywhere detection](../../internals/installanywhere/overview.md#detection-invariants).

## Static analysis

### Parse and extract InstallAnywhere metadata

Select `Installer.InstallAnywhere` through [plugin loading](../../../../use-dumplings-functions/references/plugin-loading.md). The `install-anywhere` family has no partial operation. Use full static inspection for project metadata and extraction only for required outer ZIP entries. The extractor does not recursively unpack nested payloads.

```powershell
$Info = Get-InstallAnywhereInfo -Path $InstallerFile
$WindowsActions = Get-InstallAnywhereActionEligibility -Info $Info -PlatformName 'Windows 11'
$WindowsActions | Where-Object State -NE 'False'
```

Use the action and rule evidence to identify possible Windows payloads, external prerequisites, and registry or shortcut effects. The eligibility helper evaluates supported platform rules against the supplied name and keeps target-state and custom-code rules unresolved. `Unknown` is a candidate only and does not prove the action executed. See [metadata projection](../../internals/installanywhere/overview.md#metadata-projection).

### Resolve uninstaller and ARP metadata

Use the [ARP checks](#apps--features) before promoting a static project identity to installer-level `ProductCode`.

### Determine JVM, payload architecture, and scope

Check the selected application, native payloads, and JVM separately from the launcher. Resolve scope through [the scope checks below](#scope-and-architecture).

### Validate response and JVM-dependent behavior

Read the authored silent, console, and response-file flags as leads for the [VM checks](#vm-validation). They do not prove that an unattended invocation finishes.

## Manifest shape

This shape assumes a verified silent route and location switch that need no external response file. `-i silent` selects the InstallAnywhere UI mode; it does not make authored child installers silent. See the [InstallAnywhere command-line reference](https://docs.revenera.com/installanywhere/Content/helplibrary/ia_ref_command_line_install_uninstall.htm).

```yaml
Installers:
- Architecture: x64
  InstallerType: exe # InstallAnywhere
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  InstallModes:
  - interactive
  - silent
  InstallerSwitches:
    Silent: -i silent
    SilentWithProgress: -i silent
    InstallLocation: '-DUSER_INSTALL_DIR="<INSTALLPATH>"'
  ProductCode: <VerifiedUninstallKey>
```

## WinGet defaults and overrides

WinGet supplies no InstallAnywhere switches for generic EXEs. Use the [generic EXE rules](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md) for modes and complete switch values. Using the quiet command in the progress switch slot does not establish a progress-visible mode.

## Apps & Features

A single explicit uninstall key or the enabled built-in uninstaller may identify the visible key. The built-in key derives from the product name (never `ProjectProductId`); instance management can change the key at runtime. Resolve conflicting keys, conditional registry writes, and instance suffixes through [installed-state evidence](../../workflows/installed-state.md#arp-collection).

## Scope and architecture

Explicit uninstall writes to one hive can support a scope hypothesis. Built-in registration may fall back from HKLM to HKCU, so do not use a project flag, an install path, or launcher architecture to fill in missing manifest fields. Compare the selected native payload and installed binaries.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for each distinct installer route. Check JVM-dependent selection, child installer UI and exit behavior, non-default install roots, and ARP deltas. Stop if unattended installation requires an external `installer.properties` or other response file that cannot be supplied by the WinGet route.

## Known examples

- `FlowJo.FlowJo` 10.10.0: the pinned sample exposes `FlowJo 10.10.0` as the built-in uninstall key and keeps the project UUID separate. The runtime hive remains unresolved. Structured registry actions declare associations including `.wsp`, `.jo`, and `.jot`. The `vcredist_x64.exe` action and LaunchAnywhere definitions are authored evidence only; they do not prove those actions run on every target.
