# WinRAR GUI SFX parser internals

This reference supports parser implementation and review. For installer analysis and manifest authoring, use the [WinRAR GUI SFX workflow](../../families/winrar-sfx/workflow.md).

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

The current reader handles RAR4 and RAR5 archives in a valid PE when the archive has a readable SFX comment. It interprets repeated `Presetup` and `Setup` commands. A readable RAR archive without configuration does not satisfy `Get-WinRarSfxInfo`.

## Binary structure

WinRAR GUI SFX is a PE launcher followed by a standard RAR archive. SFX commands are stored in the archive comment/configuration. They are execution metadata; they are not payload bytes.

```text
PE WinRAR SFX stub
`-- RAR archive
    +-- 52 61 72 21 1A 07 00       RAR4 signature
    |   or 52 61 72 21 1A 07 01 00 RAR5 signature
    +-- archive headers/catalog
    +-- SFX comment
    |   +-- Presetup=<command>
    |   `-- Setup=<command>
    `-- compressed entries

Presetup/Setup -> named archive entry + configured arguments
```

Dumplings asks SharpCompress for the bounded archive/comment structure, resolves configured commands against catalog entries, and applies safe-path/count/byte limits during export. The first EXE in archive order is not assumed to be the executed payload.

## Detection invariants

`Find-WinRarSfxArchive` searches the first 16 MiB by default, accepts at most 32 offsets per signature, and validates candidates through the archive reader without trusting a marker in the stub. Full inspection also requires a comment. `Test-WinRarSfx` performs that full inspection.

## Metadata projection

The result retains the archive offset and generation, comment, parsed configuration, ordered commands, and resolved payload paths. `Presetup` runs before `Setup`, with authored order retained within each stage. The wrapper leaves ProductCode, UpgradeCode, scope, and ARP identity unresolved and reports `WritesAppsAndFeaturesEntry = false` for itself. Child registration belongs to a separate parse.

## Bounds and malformed input

Extraction defaults to all members, collision prompting, 16 GiB of selected expanded output, and the shared exporter's 65,536-entry limit. Archive readers and temporary copies are closed and removed in `finally`. The selected-output limit does not limit the initial copy of the stored archive suffix.

## Performance considerations

The reader copies the embedded archive suffix to an owned temporary file for comment and catalog APIs. Extraction performs inspection first, then creates another temporary archive copy. This is disk-backed (it is not a single-open shared context), and large stored suffixes still cost I/O even when only one member is selected.

## Known gaps

No command or arbitrary script is executed. A comment with no `Presetup` or `Setup` remains recognizable archive evidence but carries an incomplete metadata diagnostic. Missing or unreadable comments reject full SFX inspection. Encrypted and unsupported codec variants remain limited by the managed archive provider.

## Implementation mapping

- Modules/Dumplings.Plugins/Plugins/Installer.WinRarSfx/Libraries/Installers/WinRarSfx.psm1

## Representative fixtures

`Tests/Installers/WinRarSfx.Tests.ps1` covers comment parsing, a leading RAR `CMT` service marker, SCREENView's configured InstallShield payload, and an official RAR5 SFX. These cases distinguish comment and container behavior; they do not prove a complete WinRAR release range.

## Source references

- [Current parser](../../../../../../Modules/Dumplings.Plugins/Plugins/Installer.WinRarSfx/Libraries/Installers/WinRarSfx.psm1)
- [Comment and real-SFX regressions](../../../../../../Modules/Dumplings.Plugins/Tests/Installers/WinRarSfx.Tests.ps1)
