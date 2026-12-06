# InstallShield ARP and silent behavior

[Back to the InstallShield workflow](workflow.md)

## Identify the visible ARP owner

For Basic MSI or InstallScript MSI, first establish that the selected MSI owns the visible entry. Use its product and upgrade evidence and the [manifest ARP rules](../../../../author-winget-manifest/references/manifest/apps-and-features.md#appsandfeaturesentries) while keeping the outer EXE type.

If the MSI hides its native entry and writes a custom one, inspect `AppsAndFeaturesInstallerType` and `AppsAndFeaturesProductCode` on the selected MSI result. Confirm visibility through [installed-state collection](../../workflows/installed-state.md#arp-collection).

For InstallScript-only media, use `$Info.InstallScriptInfo.AppsAndFeaturesEntries` as ARP evidence. Explicit uninstall registry writes and complete `RegDBSetItem` values are stronger than `Setup.ini` defaults. Preserve existing `DisplayVersion`, `Scope`, and `DefaultInstallLocation` when the returned fields remain null. Custom assignments to `IFX_*`, `UNINSTALL_*`, `ALLUSERS`, `TARGETDIR`, or `ADDREMOVE_SYSTEMCOMPONENT` can still change or hide the entry, so never turn unresolved values into stronger claims than the parser returns.

For Advanced UI, use `$Info.AdvancedUiInfo.ProductCode` (the `SuiteId`) when the suite owns the visible entry. Keep child product and upgrade codes separate. An authored parcel operation with `ARPSYSTEMCOMPONENT=1` is evidence of intended MSI hiding. Confirm which suite and parcel entries are actually visible.

## Validate silent support and nested behavior

For InstallScript-only media, inspect `$Info.InstallScriptInfo`. `Supported` is static evidence for a route without an external response file. A valid matching response already in the media can qualify. Block `ResponseFileRequired` when a caller must supply a file. Treat `Indeterminate` as unresolved and test the exact invocation. Neither a `/s` string nor a matching dialog trace substitutes for VM validation.

For MSI wrappers and suites, verify both the outer command and every selected child. Confirm that quiet and progress paths forward correctly, that prerequisite or InstallScript UI does not block, and that reboot and return codes reach WinGet as expected. In the examined `CrisisGo.CrisisGo` MSI, `/passive` requested elevation then showed interactive InstallShield UI. It did not qualify as `silentWithProgress`. Use the [canonical VM procedure](../../workflows/vm-validation.md) and [MSI elevation cases](../msi-wix/scope-and-elevation.md#scope-and-elevation).

For deep analysis or future response-file authoring, reuse the extracted `setup.inx` path and inspect the IR separately:

```powershell
$Program = Read-InstallShieldInstallScriptProgram -Path $Info.InstallScriptInfo.CompiledScriptPath
$Traces = @(Get-InstallShieldInstallScriptDialogTrace -Program $Program)
$FreshInstall = $Traces | Where-Object Scenario -EQ 'FreshInstall'

$Template = New-InstallShieldResponseFileTemplate `
  -Trace $FreshInstall `
  -ProductCode $Info.InstallScriptInfo.ProjectProductCode

$Template.Content
$Template.Diagnostics
```

The template generator fills only documented generic keys such as `Result`, `szDir`, `bOpt1`, `bOpt2`, and `BootOption`. Feature-tree/custom dialogs and unresolved branches are emitted as TODO evidence. Never remove those warnings or invent project-specific values. Validate a recorded or reviewed file structurally before VM use:

```powershell
Test-InstallShieldResponseFile -Path .\setup.iss -Trace $FreshInstall
```

These helpers assist analysis and authoring. They do not make response-file-dependent installers acceptable to winget-pkgs today.
