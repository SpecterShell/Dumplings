# dotNetInstaller workflow

## When to use

Use `InstallerType: exe` for dotNetInstaller bootstrap media. Its launcher can select several components and completion actions; one MSI inside a CAB does not necessarily identify the installed application.

## Detection

Confirm the bounded configuration resource or the supported external-configuration route. `Test-DotNetInstaller` reads structural configuration evidence without staging cabinets. Branding strings or CAB presence alone are insufficient.

## Static analysis

Select `Installer.DotNetInstaller`. The [dotNetInstaller internals](../../internals/dotnetinstaller/overview.md) describe configuration generations, command fallback, and analysis limits.

```powershell
$Info = Get-DotNetInstallerInfo -Path $InstallerFile
$Info.Commands
$Info.NestedInstallerInfos
$Info.Diagnostics
```

Reuse the result; do not invoke separate field readers. Supply already acquired trusted references and payloads explicitly when required:

```powershell
$Info = Get-DotNetInstallerInfo -Path $InstallerFile -ReferencedConfigurationPath $ReferenceFiles -CompanionPath $PayloadFiles
```

`ConfigurationPath` replaces the primary configuration; it is not a way to ignore an unresolved reference graph. The parser does not download missing input. Review unresolved references, configured completion commands, and each component's mode fallback.

Use `Get-DotNetInstallerNestedMsiSelection -Info $Info -Architecture $Architecture -InstallerLocale $InstallerLocale` before selecting identity from architecture/locale alternatives. `Ambiguous` or `NoMatch` is not permission to choose the first MSI.

```powershell
$Files = Expand-DotNetInstaller -Path $InstallerFile -DestinationPath $Folder -Name 'payload\Product.msi' -CollisionAction Rename
```

Replace the sample path with the selected catalog path. Extraction returns strings; omitting `Name` selects all embedded files. Pass explicit companions when needed and follow [wrapper composition](../../workflows/wrapper-installers.md) for nested EXE or script analysis.

## Manifest shape

This example assumes a current launcher and selected components that prove both unattended modes. Historical or differently configured artifacts need their own values.

```yaml
Installers:
- Architecture: x64
  InstallerType: exe # dotNetInstaller
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  InstallModes:
  - interactive
  - silent
  - silentWithProgress
  InstallerSwitches:
    Silent: /q /nosplash /noreboot
    SilentWithProgress: /qb /noreboot
    Log: /Log /LogFile "<LOGPATH>"
```

## WinGet defaults and overrides

The outer `InstallModes` and `InstallerSwitches` describe launcher capabilities. Use `NestedInstallModes` and diagnostics to decide which modes are proved across selected components. A launcher accepting `/q` does not prove the child avoids its interactive fallback. Older profiles may lack `/qb`, `/nosplash`, or `/noreboot`.

Do not add a blanket `/ComponentArgs "*":"/quiet /norestart"`. It can corrupt non-MSI commands or replace authored arguments. A component-specific override needs exact payload and forwarding evidence. Shared EXE field and return-code rules are in [manifest defaults](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md).

## Apps & Features

Select the matching nested MSI evidence from `NestedInstallerInfos`; do not combine mutually exclusive ProductCodes. A nested EXE or custom command needs its own parser or VM evidence. Use [ARP field guidance](../../../../author-winget-manifest/references/manifest/apps-and-features.md) for visible identity and nonredundant entries.

## Scope and architecture

Use the selected component (ignore the launcher PE). Administrator-required configuration can prove a privilege requirement without proving every child's scope. Preserve existing scope when reference or component routes remain unresolved, and validate elevation for the intended invocation.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) with the composed outer command. Check selected configurations/components, child mode fallback, downloaded prerequisites, completion-page application launches, forwarded log paths, reboot behavior, visible ARP, and exit propagation. A successful launcher exit without the intended component installed is insufficient.

## Known examples

`Wibu-Systems.CodeMeterRuntimeKit` uses a modern dotNetInstaller global cabinet with one WiX MSI repeated across locale configurations. That fixture does not establish silent behavior for arbitrary dotNetInstaller projects.
