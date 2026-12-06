# Astrum InstallWizard internals

This reference describes the compiled Astrum runtime and wire formats consumed by Dumplings. Use the [Astrum InstallWizard workflow](../../families/astrum-installwizard/workflow.md) for package analysis and manifest authoring.

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

[Architecture and format history](architecture.md#parsing-behavior).

## Binary structure

[Container layouts and record framing](binary-format.md#binary-structure).

## Detection invariants

[Structural detection rules](parser-implementation.md#detection-pipeline).

## Metadata projection

[Field sources and runtime evidence](metadata-model.md#metadata-projection).

## Bounds and malformed input

[Validation and extraction limits](parser-implementation.md#limits-and-gaps).

## Performance considerations

[Operation reuse and performance notes](parser-implementation.md#performance-considerations).

## Known gaps

[Known gaps and unresolved behavior](parser-implementation.md#limits-and-gaps).

## Implementation mapping

[Plugin files and implementation entry points](parser-implementation.md#implementation-mapping).

## Representative fixtures

[Fixture coverage and regression evidence](parser-implementation.md#coverage).

## Source references

- [Thraex Software](https://www.thraexsoftware.com/)
- [Archived Astrum InstallWizard installer](https://web.archive.org/web/20130816053259/http://www.thraexsoftware.com/download/aiw.exe)
- [Archived Astrum InstallWizard download page](https://web.archive.org/web/20120410054204id_/http://www.thraexsoftware.com/aiw/download.html)
- [Archived Astrum InstallWizard version history](https://web.archive.org/web/20120410054204id_/http://www.thraexsoftware.com/aiw/version_history.txt)
- Astrum InstallWizard 2.29.50 builder-shipped help and sample project.
- Controlled `aiw2.exe /build` output and static observations of archived builder installers from 1.80 through 2.29.50.
