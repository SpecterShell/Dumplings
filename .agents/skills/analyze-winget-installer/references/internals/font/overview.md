# Font parser internals

This reference supports parser implementation and review. For installer analysis and manifest authoring, use the [Font workflow](../../families/font/workflow.md).

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

Font analysis is only a documented research route; no installer-family plugin is implemented for it. The current analyzer has no font-specific `Get-InstallerFileTypeEvidence` branch or aggregate font metadata reader. It normally leaves an unrecognized font binary as `Unknown`.

## Binary structure

Font formats use their own signatures and table directories. The diagram describes the format boundary a future reader would need to validate. The current analyzer does not traverse these tables.

```text
Font file
+-- format signature or sfnt version
+-- table directory
`-- named tables and glyph data
```

Do not infer a font family from the extension alone. Parse the format signature and naming metadata where available. Unknown table fields remain unknown. They are not installer metadata.

## Detection invariants

The analyzer's `MZ` branch can classify a legacy executable-hosted font as a PE candidate. That only confirms a PE container without verifying the font family. A filename or extension cannot supply the missing font validation.

## Metadata projection

There is no font-family result contract for names, license fields, installed registry values, or installer switches. Keep manually established font-format evidence separate from those unimplemented outputs.

## Bounds and malformed input

A future table reader must validate offsets, counts, lengths, encodings, and enclosing collection ranges before interpreting names or glyph data. The generic analyzer does not provide those font-specific checks today.

## Performance considerations

No font-reader performance claim is available because the reader is not implemented. Generic file classification is not a benchmark for a font-table parser.

## Known gaps

Dumplings does not expose a full cross-format font metadata parser. Confirm format and names with a trusted static tool when module evidence is incomplete. External tools are research evidence and must not become parser runtime dependencies.

## Implementation mapping

The current boundary is `Get-InstallerFileTypeEvidence` in `Plugins/WinGet.Analysis/Libraries/Infrastructure/InstallerAnalyzer.psm1`. No `Installer.Font` owner is registered in the plugin store.

## Representative fixtures

There is no dedicated font-parser conformance suite. A future implementation needs valid single-font and collection inputs, malformed table ranges, and name-encoding cases before claiming static metadata support.

## Source references

- [OpenType specification](https://learn.microsoft.com/en-us/typography/opentype/spec/)
- [Current file classification](../../../../../../Modules/Dumplings.Plugins/Plugins/WinGet.Analysis/Libraries/Infrastructure/InstallerAnalyzer.psm1)
