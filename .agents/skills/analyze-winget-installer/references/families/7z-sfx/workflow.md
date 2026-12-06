# 7z SFX workflow

## When to use

Use `InstallerType: exe` for a setup-style 7z SFX that extracts and launches an installer. An embedded archive alone does not establish that behavior.

## Detection

Confirm the paired configuration markers and readable archive with `Get-SevenZipSfxInfo`. Stub names, branding, and marker strings are routing hints. The current reader requires the configured setup form and does not recognize every modified 7z SFX module.

## Static analysis

Select `Installer.SevenZipSfx` through [plugin loading](../../../../use-dumplings-functions/references/plugin-loading.md), then inspect the configured commands. See [7z SFX internals](../../internals/7z-sfx/overview.md) for the supported container and result contract.

```powershell
$Info = Get-SevenZipSfxInfo -Path $InstallerFile
$Info.Commands
$Info.Diagnostics
```

`Commands` preserves default and AutoInstall scenarios. `ExecutedPayload` is only the first default command. Check all relevant commands before selecting a child or an `-ai` scenario. Extract an exact resolved path; do not default to the first EXE in the archive:

```powershell
$Files = Expand-SevenZipSfx -Path $InstallerFile -Name '<EXACT_CHILD_PATH>' -DestinationPath $DestinationPath -CollisionAction Rename
```

Replace the placeholder with the selected catalog path. Extraction returns path strings. Analyze the child through its family workflow and follow [wrapper composition](../../workflows/wrapper-installers.md) for forwarding and ARP ownership.

## Manifest shape

This is a draft shape. Replace both switch placeholders only after validating the complete wrapper and child invocation.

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

Generic EXE has no 7z SFX switch defaults. `-y` can suppress wrapper prompts without making the configured child unattended. Do not use it as a universal silent command. Preserve configured execution prefixes and verify additional-argument forwarding for the actual module. Use the shared [defaults guidance](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md) for field omission and return codes.

## Apps & Features

The parser leaves outer identity fields null and reports no outer ARP writer. This does not describe the child. Use its structured evidence and the [installed-state workflow](../../workflows/installed-state.md) to identify the visible registration.

## Scope and architecture

Use the selected payload's architecture and install scope. Neither the SFX stub's machine type nor its temporary extraction folder proves the application's installed scope.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for the composed command. Check extraction prompts, every executed child, forwarding, visible ARP, logs, and the outer exit code. Do not bypass the configured command merely to obtain a successful silent extraction.

## Known examples

No maintained package is cited as a canonical setup-SFX example. Configuration tests establish command parsing only and do not guarantee universal silent behavior.
