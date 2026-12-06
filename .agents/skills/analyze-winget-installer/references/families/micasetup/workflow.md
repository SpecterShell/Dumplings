# MicaSetup workflow

## When to use

Use `InstallerType: exe` for a compiled MicaSetup WPF installer. Route Kachina separately even when a historical package or label associates it with MicaSetup.

## Detection

`Test-MicaSetupInstaller` requires an executable CLR host with Pack/UsePack, Option/UsePack, or Option/UseOptions evidence and one matching WPF `resources/setups/publish.7z` stream descriptor. It does not validate the archive body. A corrupt payload can still match the family and yield `CanExpand=false` during inspection. Product strings and standalone 7z signatures do not establish the family. See [MicaSetup detection](../../internals/micasetup/parser-implementation.md#detection).

## Static analysis

Select `Installer.MicaSetup` and retain the inspection result. See [MicaSetup internals](../../internals/micasetup/overview.md) for CLR and resource details.

```powershell
$Info = Get-MicaSetupInfo -Path $InstallerPath
$Info | Select-Object ConfigurationModel, BuilderGeneration, Scope, ProductCode, CanExpand, PayloadArchitectures, Diagnostics, UnresolvedFields
```

`ConfigurationModel`, `BuilderGeneration`, and `FormatCompatibility` describe compatible schemas only and do not identify the actual builder release. An early v2 release can have a v1-compatible option model. Use `OptionEvidence` and `UnresolvedExpressions` when a value is computed. `OptionValues` omits the payload password and evidence for it is redacted.

Review `SystemEffects`, `HostBehavior`, and `LicensePolicy` for setup behavior. Supported option assignments and literal static registry calls are evidence. Custom handlers, `RegistryKey` flows, and arbitrary managed code are not emulated. `MicaSetup.Security.PermissiveInstallAcl` identifies an elevated route that can grant broad inherited access to the installation folder. Validate that effect where it matters for deployment.

### Extract selected payloads

```powershell
$Files = @(Expand-MicaSetupInstaller -Path $InstallerPath -DestinationPath $DestinationPath -Name 'Product.exe' -CollisionAction Rename)
```

Use `$Info.ExeName` for `-Name` only when it resolves to the expected executable. Omitting `-Name` selects all installed payload entries plus the uninstaller when enabled and backed by a unique resource. `-RawResources` instead copies WPF stream and byte-array resources. An unresolved dynamic password blocks both modes. A constant-password read probe does not prove full extraction. The command returns caller-owned `FileInfo` objects. It closes its archive and resource streams but does not roll back prior outputs. See [extraction](../../internals/micasetup/parser-implementation.md#extraction).

## Manifest shape

```yaml
InstallerType: exe # MicaSetup
InstallModes:
- interactive
```

Add scope, architecture, and visible ARP identity only when resolved. Keep environment-variable paths from `DefaultInstallLocation` (never paths expanded on the analysis host). Use the [manifest installer-field guidance](../../../../author-winget-manifest/references/manifest/installer-fields.md) for field placement and nonredundant ARP entries.

## WinGet defaults and overrides

WinGet has no MicaSetup-specific defaults. The parser emits `interactive` and no installer switches. Generic command-line tokenization and the unfinished upstream `/q` and `/a` paths do not prove unattended support. A fork-specific silent mode requires its own behavior evidence and unattended validation.

## Apps & Features

Check whether the selected route writes the built-in HKLM key, leaves it hidden through `SystemComponent`, or writes `Uninst.dat` without built-in ARP. `KeyName` alone does not establish `ProductCode`. `IsUseRegistryPreferX86` selects the built-in view: true is 32-bit, false is 64-bit, and null uses the process default. Compare custom registry writes separately using [installed-state collection](../../workflows/installed-state.md#arp-collection).

## Scope and architecture

The parser models v1-compatible configuration as elevated machine scope. For modern configuration, review the compiled `UseElevated` call and any `RequestExecutionLevel` attribute to choose the test. Neither a request nor an unresolved result listing two candidate scopes establishes an installed route. Use `PayloadArchitectures` and native sidecars (ignore the WPF stub, path preference, or registry view).

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for every behaviorally distinct installer route before submission, even when static analysis resolves the route. Verify the actual elevation and install scope, then distinguish built-in ARP from the `Uninst.dat` path. Check custom handlers, ACL changes, and any claimed switch on the exact fork. Use [first-run association evidence](../../workflows/installed-state.md#protocol-and-file-extension-evidence) to separate app behavior from setup writes.

## Known examples

- Official v1.0 demo: Costura Pack/UsePack route.
- Official v1.1, v1.3, and v2.0 samples: legacy Option model, including the v1.1 Option/UsePack transition.
- Official v2.5.4 and v2.5.6 samples: modern Option model with payload and compiled option evidence.

See [fixture coverage](../../internals/micasetup/parser-implementation.md#coverage) and [source references](../../internals/micasetup/overview.md#source-references).
