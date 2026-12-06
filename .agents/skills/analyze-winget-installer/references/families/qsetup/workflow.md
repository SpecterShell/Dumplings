# QSetup workflow

## When to use

Use `InstallerType: exe` for a Pantaray QSetup package. This includes a single-file setup or a setup whose records need explicitly supplied split, spanned, or external media.

## Detection

The native probe `Test-QSetupStructure` checks complete framing only; it does not inspect `Setup.txt` directives or companion contents. Public `Test-QSetup` attempts inspection and can fall back to recognizing a complete zero-record split kernel. Neither Boolean result alone establishes a complete payload catalog. Product strings are insufficient. See [QSetup detection](../../internals/qsetup/parser-implementation.md#structural-detection) for the probe distinctions and [coverage](../../internals/qsetup/parser-implementation.md#coverage) for sampled layouts.

## Static analysis

Select `Installer.QSetup`. Read [QSetup internals](../../internals/qsetup/overview.md) for framing and directive rules. Inspect once, adding `-CompanionPath` with an explicit list of media files when required:

```powershell
$Info = Get-QSetupInfo -Path $InstallerPath
$Info | Select-Object MediaRoute, StructuralRoutes, CanExpand, CanExpandAllPayloads, ProductCode, Scope, PackageArchitecture, InstallerSwitches, Diagnostics
```

A readable `Setup.txt` with `SET_COMPOSER_BUILD` can produce metadata even if the record-table ending is incomplete. Check `CanExpand` for complete layout evidence and `CanExpandAllPayloads` for missing external files. Neither flag verifies every compressed body. Inspect `PayloadCatalog`, `ExecutionActions`, and `SystemEffects` for selected files, child installers, and unattended blockers. Literal setup-time association creates can be projected when unconditional. Keep runtime predicates, unsupported actions, and external DLL effects separate. Use the [wrapper workflow](../../workflows/wrapper-installers.md) for child installation or forwarding.

### Extract selected payloads

```powershell
$Files = @(Expand-QSetupInstaller -Path $InstallerPath -CompanionPath $CompanionPaths -DestinationPath $DestinationPath -Name '*.exe' -CollisionAction Rename)
```

Omit `-CompanionPath` for ordinary single-file media. Split descriptors bind the name, preamble, secret, and declared length when present. This is structural matching only and does not provide cryptographic authentication. Supply span parts without numbering gaps. Omit `-Name` for all mapped files, or use `-RawRecords` to export decoded bodies of the requested physical layer below `_qsetup\records` without following a nested wrapper. Inspection of nested or spanned media detaches temporary record paths. Run extraction against the original media and companion inputs (never against those temporary paths). The command returns caller-owned `FileInfo` objects and does not roll back partial or earlier outputs. See [extraction and ownership](../../internals/qsetup/parser-implementation.md#bounds-and-ownership).

## Manifest shape

This fragment applies only when the compiled setup supports silent operation. Use the [manifest installer-field guidance](../../../../author-winget-manifest/references/manifest/installer-fields.md) for placement and compaction.

```yaml
InstallerType: exe # QSetup
InstallModes:
- interactive
- silent
- silentWithProgress
InstallerSwitches:
  Silent: /hide
  SilentWithProgress: /silent
  InstallLocation: /InstallDir="<INSTALLPATH>"
```

## WinGet defaults and overrides

WinGet has no QSetup-specific defaults. If `HasUserInformationDialog` is true, keep only `interactive` and omit the silent switch fields. The parser still returns the install-location switch. Test execution actions that depend on user interaction; do not assume silent mode skips them. Composer's build exit code is not an installer success code.

## Apps & Features

The built-in uninstall key follows the display name when both uninstall and Add/Remove Programs directives enable it. An identified visible custom uninstall key can override that identity; hidden `SystemComponent` entries do not become visible matches. Inspect `CustomArpEntries` and `AppsAndFeaturesEntries` before choosing `ProductCode`.

Check `Uninstaller.NamingRoute` before accepting the generated command. An explicit name or matching compiled shortcut takes priority. The historical blank-name fallback is known through QSetup 7, and `<media>_<stamp>.exe` has modern QSetup 12 evidence. Blank-name cases in 8 through 11 remain unresolved without a compiled name or shortcut. Use [installed-state collection](../../workflows/installed-state.md#arp-collection) to verify that command and its visible owner.

## Scope and architecture

Use `ScopeEvidence` to distinguish explicit current-user or all-users directives from destination or PE fallback hints. A visible custom uninstall key can change the scope indicated by the directives. Use the selected command's installed state to settle mixed keys. The outer PE's elevation request does not establish scope or effective elevation. `RegistryView` reflects setup state or explicit registration, while `PackageArchitecture` can fall back to allowed-OS or launcher evidence if payload inspection does not resolve it. Verify the installed binaries.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for every behaviorally distinct installer route before submission, even when static analysis resolves the route. Verify the exact silent and install-directory arguments, user-information gating, required companions, and child execution. Match the generated uninstaller, quoting, and registry view to the selected scope. In one controlled QSetup 12 `/hide` sample, setup and uninstall returned `0` and the tuple used the 32-bit view. Do not infer a universal custom success code from that result.

## Known examples

- `Pantaray.QSetup`
- `AGTEK.Trackwork` and the related Gradework, MaterialsSA, Reveal, RevealClassify, and UndergroundSA packages.

See the [source references](../../internals/qsetup/overview.md#source-references) for Composer and Execution Engine documentation.
