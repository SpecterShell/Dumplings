# Font workflow

## When to use

Use this workflow for a supported font artifact. Do not classify an archive as a font installer when it also contains application binaries.

## Detection

Identify the font format from its binary signature and internal tables (ignore its filename extension). See [Font internals](../../internals/font/overview.md).

## Static analysis
The current store has no aggregate font reader. Establish format and naming metadata through independent static evidence. An `Unknown` analyzer result is neither font confirmation nor a font-parser rejection. See [the implemented boundary](../../internals/font/overview.md); do not invent a `Get-FontInfo` command.

## Manifest shape

```yaml
Installers:
- Architecture: neutral
  InstallerType: font
  InstallerUrl: https://example.com/Font-1.2.3.ttf
  InstallerSha256: <SHA256>
```

Font manifests belong under the `fonts` root in winget-pkgs. Omit `InstallModes` and `InstallerSwitches`.

## WinGet defaults and overrides

Compare authored fields with WinGet's defaults and keep only family-specific overrides. Follow the [manifest installer-field guidance](../../../../author-winget-manifest/references/manifest/installer-fields.md) for field placement and omission rules.

## Apps & Features

There is no font-specific ARP projection. Do not derive ProductCode or Apps & Features entries from font naming tables. Record the registration that the supported WinGet font route actually creates.

## Scope and architecture

An ordinary font's glyph tables are not CPU-specific executable payloads. Keep font metadata separate from an EXE/MSI font installer, whose scope and architecture follow its own family workflow.

## VM validation

Use the applicable [VM validation procedure](../../workflows/vm-validation.md) to confirm the manifest's font installation and registration. No executable silent switch is involved for a direct font artifact. If the download is a setup EXE, validate its actual installer route and do not apply this exception.

## Known examples

No accepted font-installer package is cited by the current parser fixture set. Add an example only after its font files and manifest behavior have been verified.
