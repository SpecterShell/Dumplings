# Chromium Setup workflow

## When to use

Use `InstallerType: exe` for Chromium-family setup executables after distinguishing the mini-installer, Chromium Updater, current Google Updater, legacy Google Update/Omaha, and vendor-specific online or offline bootstrappers. Their command lines and payload records are not interchangeable.

## Detection

Use `Test-ChromiumSetupInstaller` or a confirmed analyzer result. Detection validates a supported resource layout and bounded container ranges; a resource name, product string, or updater tag alone is insufficient. The parser separates mini-installer, Updater, and Omaha routes before applying their command-line contracts.

## Static analysis

Select `Installer.ChromiumSetup`. See [Chromium Setup internals](../../internals/chromium-setup/overview.md) for variant structures and parsing limits.

```powershell
$Info = Get-ChromiumSetupInfo -Path $InstallerFile
$Info.Variant
$Info.UpdaterTag
$Info.ExecutedPayloads
```

1. Select the matching [variant manifest](variants.md).
2. Follow [Chromium analysis](analysis.md) to identify the target application, selected payload, visible ARP owner, scope, architecture, and vendor-specific behavior.

## Manifest shape

Select the [variant manifest shape](variants.md) that matches `$Info.Variant`. Project only fields supported by parser or VM evidence into the installer entry.

## WinGet defaults and overrides

WinGet supplies no Chromium-specific switches for generic `exe`. Keep the selected variant's complete, validated command. Preserve vendor switch spelling, launch suppression, and supported no-reboot options. Follow [installer-field guidance](../../../../author-winget-manifest/references/manifest/installer-fields.md) for placement and omission rules.

## Apps & Features

ProductCode remains unresolved for every supported Chromium-family variant. Preserve accepted existing identity during updates and obtain a new package's key through installed-state comparison. An updater `appguid` is protocol identity. Use [target and ARP ownership analysis](analysis.md#identify-the-target-and-visible-arp-owner) to distinguish the browser, updater, and downloaded application.

## Scope and architecture

Use the [scope and architecture analysis](analysis.md#determine-scope-and-target-architecture) for the selected variant. Preserve existing manifest intent and use VM validation when either value is conditional or unresolved.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for the selected variant. Confirm the final target and ARP identity, command forwarding, scope, and launch suppression. Online wrappers also require evidence of the downloaded target in addition to the outer updater's successful exit.

## Known examples

- `Google.Chrome.EXE`: Chromium mini-installer behavior.
- `Brave.Brave`: vendor-specific Chromium install modes.
- `360.360Ent`: vendor-specific payload and switch behavior with ProductCode left to installed-state evidence.
- `Microsoft.EdgeWebView2Runtime`: runtime-specific Chromium Setup identity.
- `Vivaldi.Vivaldi`: vendor resource-layout differences.
