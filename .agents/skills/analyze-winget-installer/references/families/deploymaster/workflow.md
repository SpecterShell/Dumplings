# DeployMaster workflow

## When to use

Use `InstallerType: exe` for DeployMaster setup packages. Classic media and locator-based media have different silent and ARP behavior. Select guidance from the exact parse (ignore the installer name or application version).

## Detection

`Test-DeployMaster` attempts the full parser. The locator route binds the PE overlay, checked package-control range, and runtime identity. The classic route binds the BZip2 runtime and zlib catalog to the payload tail. Standalone compression signatures and DeployMaster strings are insufficient. See [detection and dispatch](../../internals/deploymaster/parser-implementation.md#detection) for validation rules.

## Static analysis

Select `Installer.DeployMaster`. Read [DeployMaster internals](../../internals/deploymaster/overview.md) for the profile catalog and reuse one inspection result:

```powershell
$Info = Get-DeployMasterInfo -Path $InstallerPath
$Info | Select-Object OverlayInfo, Scope, SupportedScopes, DefaultScope, RequiresAdministrativeRights, ApplicationArchitectures, ProductCode, InstallModes, InstallerSwitches, Diagnostics, UnresolvedFields
```

`OverlayInfo.FormatProfile` and the observed range explain the route. Classic inspection can return identity, payload, and registry evidence even when prerequisites or completion actions are opaque. For locator media, review `PackageSettings`, `UpdatePolicy`, `ExpirationPolicy`, and `SupportedWindowsVersions` for portable, update, running-process, expiration, and platform conditions. A compiled expiration date does not identify its authoring mode. Do not directly convert platform codes to `MinimumOSVersion`.

Use `Prerequisites`, `SupportDlls`, and `ExecutedPayloads` to identify behavior not settled by the package records. The registerable file types in `FileAssociations` may include actions with no resolved executable. Do not treat an unresolved index as an installed command. Follow the [wrapper workflow](../../workflows/wrapper-installers.md) for selected child packages. A support DLL's presence does not prove its effects.

### Expand bounded content

```powershell
$Files = @(Expand-DeployMasterInstaller -Path $InstallerPath -DestinationPath $DestinationPath -Name 'Payload/*' -CollisionAction Rename)
```

The command returns files written as `FileInfo` objects. Omitting `-Name` selects the whole extraction catalog, including available `Runtime` cores and `Metadata` records. Output is not an installed tree. The caller owns it. Failure does not roll back earlier files. See the [extraction contract](../../internals/deploymaster/parser-implementation.md#extraction).

## Manifest shape

This fragment is for locator media whose normal installation route supports the shown folder override. Use the [manifest installer-field guidance](../../../../author-winget-manifest/references/manifest/installer-fields.md) for field placement.

```yaml
InstallerType: exe # DeployMaster
InstallModes:
- interactive
- silent
InstallerSwitches:
  Silent: /silent
  SilentWithProgress: /silent
  InstallLocation: /appfolder "<INSTALLPATH>"
```

## WinGet defaults and overrides

WinGet has no DeployMaster-specific defaults. Classic media is projected as interactive only with no switches. Locator media gets `/silent` in both switch slots without a distinct progress mode. `CommandLineSwitches` separates optional runtime capabilities from suggested manifest fields. Use `/userall` only for dual-scope media that exposes it. The `/portable` and `/noadmin` command evidence depends on the bounded runtime token check. For portable-only media, review the actual supported folder override; do not assume `/appfolder` or classify the artifact itself as portable.

## Apps & Features

For the normal locator route, choose the applicable `BuiltInRegistrationVariants` record by scope and installed architecture. The built-in key is the package display name. Match explicit Registry-tab custom entries separately and exclude hidden `SystemComponent` rows from visible matching. Portable mode `Always` suppresses normal-install ARP evidence. `UserChoice` retains both routes.

Classic 2.5.3 live evidence establishes a 32-bit HKLM key, combined display name, and a shared `%WINDOWS%\UnDeploy.exe` command. Do not supply missing `Publisher` or `DisplayVersion` values or extend that result to later classic samples. See [uninstaller and ARP](../../internals/deploymaster/metadata-model.md#uninstaller-and-arp) for quoting and deployment logs. Use the [installed-state workflow](../../workflows/installed-state.md#arp-collection) to record the selected route.

## Scope and architecture

The marker-6 identity route can write HKCU while running with administrative rights. Use the package's scope options to select the normal and dual-scope cases to test against launch elevation and previous installation state. Neither `RequiresAdministrativeRights` nor the outer PE alone proves how the runtime elevates. Use `ApplicationArchitectures` for payload selection and keep `InstallerArchitecture` and OS applicability separate.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for every behaviorally distinct installer route before submission, even when static analysis resolves the route. For locator media, verify that the chosen command installs the expected architecture and scope or takes the intended portable route. Sampled machine-scope media can exit unelevated without installing. Check the registered command and deployment log, then verify removal: some archived 6.x uninstallers left a stale key. For classic media, start with the interactive route and do not inherit locator switches.

## Known examples

- `Brinno.BrinnoVideoPlayer`: locator-based production media with VM-observed x86 HKLM EXE registration.
- Classic 2.5.3 demo and controlled locator media: [fixture and installed-state evidence](../../internals/deploymaster/parser-implementation.md#coverage).

See the [source references](../../internals/deploymaster/overview.md#source-references) for the manual and archived builders.
