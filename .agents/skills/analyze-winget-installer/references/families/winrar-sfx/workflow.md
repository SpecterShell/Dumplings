# WinRAR GUI SFX workflow

## When to use

Use `InstallerType: exe` for a WinRAR setup wrapper that extracts and launches a configured installer. Do not infer installation from a RAR archive or extraction UI alone.

## Detection

Confirm a valid PE, readable RAR4/RAR5 archive, and SFX comment with `Get-WinRarSfxInfo`. Branding strings and archive signatures alone do not prove the configured execution route.

## Static analysis

Select `Installer.WinRarSfx` through [plugin loading](../../../../use-dumplings-functions/references/plugin-loading.md). The [WinRAR SFX internals](../../internals/winrar-sfx/overview.md) describe recognition, result fields, and extraction limits.

```powershell
$Info = Get-WinRarSfxInfo -Path $InstallerFile
$Info.Commands
$Info.Diagnostics
```

Inspect all `Presetup` and `Setup` commands. Presetup runs first, with authored order retained within each stage. An unresolved command requires further evidence.

```powershell
$Files = Expand-WinRarSfx -Path $InstallerFile -Name '<EXACT_CHILD_PATH>' -DestinationPath $DestinationPath -CollisionAction Rename
```

Replace the placeholder with the resolved catalog path. The extractor returns path strings. Follow the selected child's workflow and [wrapper composition](../../workflows/wrapper-installers.md), including required support files.

## Manifest shape

Replace these placeholders with the complete validated command. Do not substitute a generic `/S`.

```yaml
Installers:
- Architecture: x64
  InstallerType: exe
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  InstallerSwitches:
    Silent: '<VALIDATED_WRAPPER_AND_CHILD_ARGUMENTS>'
    SilentWithProgress: '<VALIDATED_WRAPPER_AND_CHILD_ARGUMENTS>'
```

## WinGet defaults and overrides

WinGet supplies no WinRAR SFX defaults for generic EXE. Wrapper UI suppression and child silent arguments are separate decisions. Preserve the actual forwarding syntax and follow the shared [defaults guidance](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md).

## Apps & Features

The outer reader leaves product identity and registration unresolved. Model the child that owns visible ARP (never the extraction stub). See [installed-state interpretation](../../workflows/installed-state.md).

## Scope and architecture

Use the selected child and installed application evidence. A temporary extraction directory or the outer PE architecture does not determine application scope or architecture.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md). Check both command stages, quoting and forwarding, extraction prompts, required support files, visible ARP, logging, and exit propagation.

## Known examples

`Lakes.SCREENView` has a configured `setup.exe /w` InstallShield child. The `/w` is configuration evidence only and is not the child's silent switch. Recheck the current artifact before reusing the chain.
