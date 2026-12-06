# Generic EXE fallback workflow

## When to use

Use this page only after structured static detection fails. Known families must use their focused page even when WinGet's manifest `InstallerType` is generic `exe`.

## Detection

Run the static analyzer, then secondary Detect It Easy and Exeinfo PE diagnostics. Do not assign a family from a filename, icon, version string, archive signature alone, or an online `--silent` mention.

## Static analysis

The [generic EXE internals](../../internals/generic-exe/overview.md) describe the fallback evidence boundary. There is no generic family parser that can supply missing ARP or switch metadata.

### Exhaust structured static detection

Use `Get-WinGetInstallerAnalysis` and [Installer analysis](../../workflows/installer-analysis.md). If no parser recognizes the file, record bounded PE, resource, archive, and string evidence without guessing command-line behavior.

Check that a suspected family's plugin and required backend are enabled before calling it unsupported. Missing parser selection is different from a parser rejecting the artifact. Inspect confirmed results separately from routing hints and detector failures.

### Inspect an unidentified GUI executable in the VM

If a GUI executable remains unidentified after static analysis, launch it interactively in a clean, checkpointed VM and inspect its interface before treating it as an installer. Follow [VM validation](../../workflows/vm-validation.md) for staging, hash verification, visible desktop execution, and before/after state capture. The [malware-alert stop rule](../../workflows/installer-analysis.md#stop-on-malware-alerts) applies before and during this inspection.

Record a screenshot and whether the executable opens an application, setup wizard, self-extractor, or download bootstrapper. Compare filesystem and registry changes to check for installed files, shortcuts, or an uninstall entry. An application window alone does not prove portability because first-run setup may still install or register the application. Confirm that it runs from its supplied files without an installation step before routing it to the [portable workflow](../portable/workflow.md).

If it performs installation without a recognized family, continue this custom-installer workflow. Inspect any nested payload separately. Preserve the evidence and restore the checkpoint before testing silent switches. If the interface and state changes leave the classification unresolved, warn the user and do not guess an installer type.

### Find matching publisher evidence

Use `winget search` to find other accepted packages from the same publisher. Navigate directly to those manifest paths and corresponding Dumplings tasks. Reuse a switch only when the current artifact has the same installer family and configuration. Publisher identity alone is insufficient.

### Identify nested payload and visible ARP ownership

Do not infer ARP type from the outer EXE. Route every extracted or downloaded payload through static analysis independently and follow [Installed-state and association workflow](../../workflows/installed-state.md) when the visible owner remains ambiguous.

### Determine architecture, scope, and elevation

Use payload architecture and installed executable evidence (do not rely on the bootstrapper stub or ARP hive alone). Treat UAC, privilege fallback, and per-user/per-machine behavior as unresolved until static control flow or VM evidence proves them.

### Validate generic switches one at a time

For a confirmed custom installer with no stronger switch evidence, test `/S`, `/silent`, `/quiet`, `-s`, `--silent`, and `--quiet` individually in a restored VM. Do not combine guesses. Accept a switch only when there is no blocking UI and installed files, visible ARP, scope, and process exit code agree. A zero exit code alone is insufficient.

Unknown EXE families require validation for cancellation, reboot handling, architecture, install location, and downloaded payloads. Specify only `interactive` and `silent` unless a distinct silent-with-progress route is proved.

Block submission when silent installation requires a response file, unavoidable user interaction, or unsupported automation. Before finishing, trace every manifest field to static evidence or a recorded VM result.

## Manifest shape

Use the manifest-authoring [field placement](../../../../author-winget-manifest/references/manifest/installer-fields.md) and [defaults](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md) rules. This draft contains placeholders and does not list switches to try together.

```yaml
Installers:
- Architecture: x64
  InstallerType: exe
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  InstallModes:
  - interactive
  - silent
  InstallerSwitches:
    Silent: <COMPLETE-SILENT-COMMAND>
    SilentWithProgress: <COMPLETE-SILENT-WITH-PROGRESS-COMMAND>
```

Remove `silentWithProgress` from `InstallModes` when the installer does not implement a distinct supported mode. If a fully silent command is proven, copy that complete command into `InstallerSwitches.SilentWithProgress` so WinGet's default invocation remains unattended and generic EXE validation has both required switch fields.

## WinGet defaults and overrides

WinGet supplies no default switches for generic `InstallerType: exe`.

- Explicitly write the complete supported `InstallModes` array.
- Provide complete `Silent` and `SilentWithProgress` values; WinGet cannot infer or merge them.
- Keep no-reboot arguments in silent fields and mode-independent launch suppression in `Custom`.
- Add logging and install-location switches only when verified.
- Do not copy defaults from MSI, Inno, NSIS, Burn, or a guessed installer family.

## Apps & Features

Use VM deltas and [installed-state interpretation](../../workflows/installed-state.md). A generic fallback or PE product string does not establish a ProductCode, visible ARP entry, or MSI registration. Preserve accepted existing identity unless stronger evidence replaces it.

## Scope and architecture

Check installed payload architecture and actual user/machine behavior. The outer PE, extraction folder, or requested execution level alone cannot settle every case. Preserve existing authored scope until the chosen route is proved.

## VM validation

Follow [VM validation workflow](../../workflows/vm-validation.md) for every unproved switch, mode, exit code, scope, elevation route, architecture, payload download, and visible ARP entry. A zero exit code without installed-state evidence is insufficient.

## Known examples

Generic EXE is a fallback format category. Use accepted packages from the same publisher and installer lineage; do not treat one package as a canonical generic example.
