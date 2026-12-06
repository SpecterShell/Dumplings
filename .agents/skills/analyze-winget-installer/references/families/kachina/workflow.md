# Kachina workflow

## When to use

Use `InstallerType: exe` when static analysis confirms a Kachina setup. Kachina and MicaSetup have unrelated containers. An application framework, branding string, or BetterGI's migration history does not select the family.

## Detection

Use `Test-KachinaInstaller` or the analyzer's confirmed family result. The detector requires a valid PE, bounded records, one valid configuration, and consistent indexed boundaries. A `!KachinaInstaller!` marker alone is insufficient.

## Static analysis

Select `Installer.Kachina` and use [Kachina internals](../../internals/kachina/overview.md) for format generations, record layouts, and result limits.

```powershell
$Info = Get-KachinaInfo -Path $InstallerPath
$Info | Select-Object ProductCode, DisplayName, DisplayVersion, Scope, SupportedScopes, UacStrategy, PayloadArchitectures, Diagnostics, UnresolvedFields
```

Reuse the result. `ProductCode` comes from the configured `regName`; use payload evidence for application architecture. Inspect `RuntimePackages` and `Sources` before assuming the artifact is fully offline. Config-only media does not cause the parser to fetch target metadata or payloads.

```powershell
Expand-KachinaInstaller -Path $InstallerPath -DestinationPath $Destination -Name '*.exe' -CollisionAction Rename
```

Omitting `Name` selects all normal payloads, including reconstructed updater/uninstaller files. `RawEntries` also exposes control, patch, and prerequisite records for inspection. An HDiff record is not a complete installed file, and the parser does not apply it to a base installation. Preserve required companions for [payload architecture and dependencies](../portable/workflow.md#scope-and-architecture).

## Manifest shape

This machine example assumes the artifact supports and has passed the Program Files route. Do not apply its scope or elevation to a user variant without evidence.

```yaml
Architecture: x64
InstallerType: exe # Kachina
Scope: machine
InstallModes:
- interactive
- silent
- silentWithProgress
InstallerSwitches:
  Silent: -S
  SilentWithProgress: -I
  InstallLocation: -D "<INSTALLPATH>"
ProductCode: <regName>
```

## WinGet defaults and overrides

Generic EXE supplies no Kachina switches. Retain the proven `-S`, `-I`, and quoted `-D` forms for the selected artifact. Add elevation requirements only from the chosen route's evidence. Follow [manifest defaults](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md) for shared fields and return codes.

## Apps & Features

The key name is `regName`. The runtime writes HKLM when elevated and HKCU otherwise, so one key name can have different scope outcomes. Use the selected visible registration and [ARP field rules](../../../../author-winget-manifest/references/manifest/apps-and-features.md); do not copy every raw registry value into the manifest.

## Scope and architecture

`force` supports the elevated machine route. `prefer-admin` and `prefer-user` depend on the selected directory and privileges. A writable private `-D` destination does not act as a dedicated user-scope switch. Validate that exact route before authoring it. Use `PayloadArchitectures` and primary-binary evidence (ignore the native/Tauri stub).

## VM validation

Complete [VM validation](../../workflows/vm-validation.md), testing `-S` and `-I` separately. Check child/runtime acquisition, application launch, logs, exit codes, and the selected hive and location. For a user route, verify the private destination works without elevation. If runtimes are configured, start from a checkpoint without them and check whether the artifact embeds or downloads them.

## Known examples

- AkashaNavigator 1.4.0: a fixture with indexed payloads, a patch record, and runtime-source evidence.
- `babalae.BetterGI` 0.40 and 0.63: fixtures covering different metadata/runtime configurations. Recheck the current artifact without inferring its behavior from those versions.
