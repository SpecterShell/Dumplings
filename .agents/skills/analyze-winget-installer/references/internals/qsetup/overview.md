# QSetup internals

This page records the QSetup structures consumed by Dumplings. Use the [QSetup workflow](../../families/qsetup/workflow.md) for package analysis and manifest authoring.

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

[Validation and extraction limits](parser-implementation.md#bounds-and-ownership).

## Performance considerations

[Operation reuse and performance notes](parser-implementation.md#performance-considerations).

## Known gaps

[Known gaps and unresolved behavior](parser-implementation.md#known-gaps).

## Implementation mapping

[Plugin files and implementation entry points](parser-implementation.md#implementation-mapping).

## Representative fixtures

[Fixture coverage and regression evidence](parser-implementation.md#coverage).

## Source references

- [Pantaray QSetup manual](https://www.panta-ray.com/pdf/qsetup_manual.pdf)
- [QSetup Execution Engine](https://www.pantaray.com/execute.html)
- [QSetup execution command reference](https://www.pantaray.com/execution_cmd.html)
- [Archived QSetup builder installers](https://web.archive.org/web/*/https://www.panta-ray.com/qstp.exe)
- [Archived alternate QSetup builder path](https://web.archive.org/web/*/http://www.pantaray.com/qstp.exe)
