# IExpress workflow

## When to use

Use `InstallerType: exe` for an IExpress/WExtract package that launches an installation command. Extraction-only packages need a separate deployment decision.

## Detection

Confirm the WExtract identity or paired named resources, plus a bounded cabinet. Strings such as `IExpress` or `Extracting files` are hints. The registered probe checks structure; a successful information read also establishes readable configuration and CAB catalogs.

## Static analysis

Select `Installer.IExpress` through [plugin loading](../../../../use-dumplings-functions/references/plugin-loading.md). Use [IExpress internals](../../internals/iexpress/overview.md) for the probe and result boundaries.

```powershell
$Info = Get-IExpressInfo -Path $InstallerFile
$Info.Configuration
$Info.Commands
$Info.Diagnostics
```

`Commands` retains the source of normal, post-run, administrator-quiet, and user-quiet commands. These are alternatives or phases and do not all necessarily run together. Inspect the command selected by the intended quiet invocation.

```powershell
$Files = Expand-IExpressInstaller -Path $InstallerFile -Name '<EXACT_CHILD_PATH>' -DestinationPath $DestinationPath -CollisionAction Rename
```

Replace the placeholder with the selected CAB member. Results are path strings. Route the child independently and use [wrapper composition](../../workflows/wrapper-installers.md) for support files, forwarding, and ARP ownership. The parser reads compiled resources (never an original SED project) and never runs `/C`.

## Manifest shape

A quiet wrapper invocation is sufficient only when its selected child command is also unattended. Replace the placeholders with that complete validated route.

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

Generic EXE has no IExpress defaults. `/Q`, extraction options, and `/C:<command>` have different purposes. An override must preserve the exact command and quoting needed by the selected payload. Do not assume a universal `/L` logging option. Use a proven child log switch only when the wrapper forwards it. Follow [defaults and return codes](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md).

## Apps & Features

The WExtract reader reports no outer ARP writer and leaves its identity null. Use the selected child's evidence and [installed-state interpretation](../../workflows/installed-state.md). A CAB containing an MSI does not prove that the configured command runs it.

## Scope and architecture

Use the child and installed application (ignore the WExtract stub or extraction target). Administrator and user quiet resources may select different commands.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md). Check the selected quiet command, overriding/forwarding syntax, prompts, log destination, child registration, reboot handling, and outer exit code. Test command quoting through the canonical guest execution procedure.

## Known examples

- `Microsoft.NetMon`: configured WiX/MSI child.
- `Microsoft.VCRedist.2005.x64` and `Microsoft.VCRedist.2005.x86`: check the matching accepted manifests for their package-specific MSI command composition.
- `SonicWall.GlobalVPNClient` version `4.9.0.1202`: `RunMSI.exe` is the configured child while the CAB also contains `GVCInstall64.msi`. Do not select the MSI by extension alone.
