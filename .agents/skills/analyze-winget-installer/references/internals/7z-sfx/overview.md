# 7z SFX parser internals

This reference supports parser implementation and review. For installer analysis and manifest authoring, use the [7z SFX workflow](../../families/7z-sfx/workflow.md).

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

The current reader handles PE setup stubs containing a paired UTF-8 configuration block and a readable embedded 7z archive. It interprets `ExecuteFile`, repeated `RunProgram`, and `AutoInstall` scenarios without running them. An ordinary 7z archive or a bare self-extracting archive without this setup configuration is outside that contract.

## Binary structure

The parser treats 7z SFX as a PE launcher, a UTF-8 configuration record, and a standard 7z archive. The configured command determines execution; archive order alone does not.

```text
PE SFX stub
+-- [abs] configuration block (normally within the first 2 MiB)
|   +-- ";!@Install@!UTF-8!" + CR/LF
|   +-- UTF-8 key="value" records
|   `-- ";!@InstallEnd@!"
`-- [abs] 7z archive
    +-- 37 7A BC AF 27 1C          7z signature
    +-- 7z start header/catalog
    `-- packed payload streams

RunProgram / ExecuteFile / AutoInstall -> named archive entry + arguments
```

The configuration delimiters and 7z signature are absolute-file search targets. Values are decoded as UTF-8 and may be repeated. `Expand-SevenZipSfx` passes only the bounded archive range to SharpCompress and applies entry-count, expanded-byte, duplicate-path, and traversal limits.

## Detection invariants

`Get-SevenZipSfxInfo` requires a valid PE, finds the configuration start within the first 2 MiB, bounds the closing-marker search to a further 2 MiB, and opens the archive following that pair. `Test-SevenZipSfx` calls this complete inspection and catches failure. It is not a header-only probe.

## Metadata projection

`ExecuteFile` takes precedence over `RunProgram`; absent both, the default command is `setup.exe`. Repeated command records retain authored order, while `hidcon:`, `nowait:`, and `fm<number>:` prefixes remain separate execution evidence. The result exposes `Configuration`, `Commands`, `ExecutedPayloads`, `PayloadArguments`, and `NestedFiles`. Unresolved commands produce structured `Diagnostics`.

The outer stub returns null product identity, scope, and install-location fields with `WritesAppsAndFeaturesEntry = false`. Those are wrapper fields; parse the selected child independently to determine whether it writes an ARP entry.

## Bounds and malformed input

`Expand-SevenZipSfx` defaults to all members, prompts only for actual collisions, and allows at most 16 GiB of selected expanded output by default. The shared exporter defaults to 65,536 selected entries and validates output paths. These export limits do not turn the information reader's catalog enumeration into a bounded-entry scan.

## Performance considerations

Information parsing enumerates the catalog without extracting payloads, but performs separate PE, marker, configuration, and archive reads. Extraction calls information parsing first and then reopens the archive range. Do not describe this implementation as one-open or parse-once. Selected extraction still avoids exporting unrelated members.

## Known gaps

The reader does not emulate arbitrary SFX modules, prove a child's silent switches, or obtain its ARP identity. A configuration command that does not resolve to a catalog entry remains incomplete evidence. Codec or encrypted-archive failures are not grounds for guessing a payload.

## Implementation mapping

- Modules/Dumplings.Plugins/Plugins/Installer.SevenZipSfx/Libraries/Installers/SevenZipSfx.psm1

## Representative fixtures

`Tests/Installers/SevenZipSfx.Tests.ps1` checks `ExecuteFile` precedence, `setup.exe` fallback, repeated `RunProgram` and `AutoInstall`, and execution-prefix preservation. Those configuration tests do not establish compatibility with every vendor's modified SFX stub.

## Source references

- [7-Zip SFX setup source](https://github.com/ip7z/7zip/blob/main/CPP/7zip/Bundles/SFXSetup/SfxSetup.cpp)
- [Current parser and command projection](../../../../../../Modules/Dumplings.Plugins/Plugins/Installer.SevenZipSfx/Libraries/Installers/SevenZipSfx.psm1)
- [Configuration regressions](../../../../../../Modules/Dumplings.Plugins/Tests/Installers/SevenZipSfx.Tests.ps1)
