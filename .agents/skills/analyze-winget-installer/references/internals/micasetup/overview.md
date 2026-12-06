# MicaSetup internals

This reference describes MicaSetup's compiled installer structure and runtime evidence. Use the [MicaSetup workflow](../../families/micasetup/workflow.md) for manifest authoring and validation.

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

[Validation and extraction limits](parser-implementation.md#limits-and-gaps).

## Performance considerations

[Operation reuse and performance notes](parser-implementation.md#performance-considerations).

## Known gaps

[Known gaps and unresolved behavior](parser-implementation.md#known-gaps).

## Implementation mapping

[Plugin files and implementation entry points](parser-implementation.md#implementation-mapping).

## Representative fixtures

[Fixture coverage and regression evidence](parser-implementation.md#coverage).

## Source references

- [lemutec/MicaSetup](https://github.com/lemutec/MicaSetup)
- [MicaSetup v1 branch](https://github.com/lemutec/MicaSetup/tree/v1)
- [MicaSetup v2 branch](https://github.com/lemutec/MicaSetup/tree/v2)
- [MicaSetup option schema](https://github.com/lemutec/MicaSetup/blob/v2/build/MicaSetup/Option.cs)
- [MicaSetup v1.0 Pack schema](https://github.com/lemutec/MicaSetup/blob/v1.0.0/src/MicaSetup.Core/Pack.cs)
- [MicaSetup v1.0 UsePack host](https://github.com/lemutec/MicaSetup/blob/v1.0.0/src/MicaSetup/Program.cs)
- [MicaSetup generated host](https://github.com/lemutec/MicaSetup/blob/v2/build/MicaSetup/Program.cs)
- [MicaSetup install runtime](https://github.com/lemutec/MicaSetup/blob/v2/build/MicaSetup/Helper/Setup/InstallHelper.cs)
- [MicaSetup installation view model](https://github.com/lemutec/MicaSetup/blob/v2/build/MicaSetup/ViewModels/Inst/InstallViewModel.cs)
- [MicaSetup folder security helper](https://github.com/lemutec/MicaSetup/blob/v2/build/MicaSetup/Helper/System/SecurityControlHelper.cs)
- [MicaSetup host-builder extensions](https://github.com/lemutec/MicaSetup/blob/v2/build/MicaSetup/Design/Hosts/HostBuilderExtension.cs)
- [MicaSetup uninstall registry helper](https://github.com/lemutec/MicaSetup/blob/v2/build/MicaSetup/Helper/System/RegistyUninstallHelper.cs)
- [MicaSetup command-line parser](https://github.com/lemutec/MicaSetup/blob/v2/build/MicaSetup/Helper/CommandLineHelper.cs)
- [.NET `ResourceReader`](https://github.com/dotnet/runtime/blob/main/src/libraries/System.Private.CoreLib/src/System/Resources/ResourceReader.cs)
- [ECMA-335 standard](https://ecma-international.org/publications-and-standards/standards/ecma-335/)
