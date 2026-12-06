# CreateInstall internals

This reference describes CreateInstall's compiled installer structures and generated runtime behavior. Use the [CreateInstall workflow](../../families/createinstall/workflow.md) for package analysis and manifest authoring.

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

[Architecture and format history](architecture.md#parsing-behavior).

## Binary structure

[Container layouts and record framing](binary-format.md#binary-structure).

## Detection invariants

[Structural detection rules](parser-implementation.md#structural-detection).

## Metadata projection

[Field sources and runtime evidence](metadata-model.md#metadata-projection).

## Bounds and malformed input

[Validation and extraction limits](parser-implementation.md#limits-and-gaps).

## Performance considerations

[Operation reuse and performance notes](parser-implementation.md#performance-considerations).

## Known gaps

[Known gaps and unresolved behavior](parser-implementation.md#remaining-unsupported-behavior).

## Implementation mapping

[Plugin files and implementation entry points](parser-implementation.md#implementation-mapping).

## Representative fixtures

[Fixture coverage and regression evidence](parser-implementation.md#coverage).

## Source references

- [CreateInstall product and download history](https://www.createinstall.com/download-free-trial.html)
- [CreateInstall release history](https://www.createinstall.com/history.html)
- [CreateInstall help and Gentee scripting overview](https://www.createinstall.com/help/index.html)
- [Gentee GEA source index](https://www.gentee.com/source/src/projects/gea/index.htm)
- Local Gentee 3.6.1 source checkout (`gea.g`, `gead.g`, `geadfile.g`, `geacommon.g`, LZGE and Huffman C sources, `geload.c`, `cmdlist.c`, `launcher.c`, and `lib/registry/registry.g`) used to verify the parser against the reference implementation alongside observed output.
