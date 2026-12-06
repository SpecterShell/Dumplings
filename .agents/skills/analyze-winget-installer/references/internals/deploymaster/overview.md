# DeployMaster parser internals

This reference supports parser implementation and review. For installer analysis and manifest authoring, use the [DeployMaster workflow](../../families/deploymaster/workflow.md).

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

[Architecture and format history](architecture.md#parsing-behavior).

## Binary structure

[Container layouts and record framing](binary-format.md#binary-structure).

## Detection invariants

[Structural detection rules](parser-implementation.md#detection).

## Metadata projection

[Field sources and runtime evidence](metadata-model.md#metadata-projection).

## Bounds and malformed input

[Validation and extraction limits](parser-implementation.md#bounds-and-invariants).

## Performance considerations

[Operation reuse and performance notes](parser-implementation.md#performance-considerations).

## Known gaps

[Known gaps and unresolved behavior](parser-implementation.md#known-gaps).

## Implementation mapping

[Plugin files and implementation entry points](parser-implementation.md#implementation-mapping).

## Representative fixtures

[Fixture coverage and regression evidence](parser-implementation.md#coverage).

## Source references

- [DeployMaster manual](https://www.deploymaster.com/manual.html)
- [DeployMaster silent installation](https://www.deploymaster.com/manual.html#silent)
- [DeployMaster version history](https://www.deploymaster.com/history.html)
- [Archived DeployMaster builder media](https://web.archive.org/web/*/https://download.jgsoft.com/deploymaster/SetupDeployMasterDemo.exe)
