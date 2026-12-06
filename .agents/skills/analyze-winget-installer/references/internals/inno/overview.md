# Inno Setup internals

This directory explains how Inno Setup turns an `.iss` script and source files into an installer, how that installer starts, how setup records are evaluated, how installation and rollback work, and how the uninstaller reconstructs the reverse operations.

The emphasis is the Inno Setup producer and runtime. Dumplings-specific parser details are kept in [parser implementation notes](parser-implementation.md).

Use the [Inno Setup package workflow](../../families/inno/workflow.md) when the immediate goal is a WinGet manifest.

## Supported formats and variants

[Architecture and format history](architecture.md#parsing-behavior).

## Binary structure

[Container layouts and record framing](binary-format.md#binary-structure) and [compiler output assembly](compiler-and-output.md).

## Detection invariants

[Structural detection rules](parser-implementation.md#parsing-behavior).

## Metadata projection

[Field sources and runtime evidence](metadata-model.md#metadata-projection) and [constants, expressions, and Pascal Script](scripting-and-expressions.md).

## Bounds and malformed input

[Validation and extraction limits](parser-implementation.md#required-validation).

## Performance considerations

[Operation reuse and performance notes](parser-implementation.md#performance-considerations).

## Known gaps

[Known gaps and unresolved behavior](parser-implementation.md#limits-and-gaps).

## Implementation mapping

### Important source units

The official source is the primary specification.

| Area | Source |
| --- | --- |
| Shared serialized structures and IDs | `Projects/Src/Shared.Struct.pas` |
| Record serialization | `Projects/Src/Shared.SetupEntFunc.pas` |
| Compiler parser and output assembly | `Projects/Src/Compiler.SetupCompiler.pas` |
| Compression writer | `Projects/Src/Compiler.CompressionHandler.pas` |
| Outer loader | `Projects/SetupLdr.dpr` |
| Setup process entry | `Projects/Setup.dpr`, `Projects/Src/Setup.Start.pas` |
| Setup initialization and constants | `Projects/Src/Setup.MainFunc.pas` |
| Installation and ARP | `Projects/Src/Setup.Install.pas` |
| File extraction | `Projects/Src/Setup.FileExtractor.pas` |
| Script runtime bindings | `Projects/Src/Setup.ScriptRunner.pas`, `Setup.ScriptFunc.pas` |
| Uninstall log and replay | `Projects/Src/Setup.UninstallLog.pas`, `Setup.Uninstall.pas` |

## Representative fixtures

[Fixture coverage and regression evidence](parser-implementation.md#regression-evidence).

## Source references

- [SetupLdr.dpr](https://github.com/jrsoftware/issrc/blob/main/Projects/SetupLdr.dpr)
- [Setup.dpr](https://github.com/jrsoftware/issrc/blob/main/Projects/Setup.dpr)
- [Setup.Start.pas](https://github.com/jrsoftware/issrc/blob/main/Projects/Src/Setup.Start.pas)
- [Shared.Struct.pas](https://github.com/jrsoftware/issrc/blob/main/Projects/Src/Shared.Struct.pas)
- [Shared.SetupEntFunc.pas](https://github.com/jrsoftware/issrc/blob/main/Projects/Src/Shared.SetupEntFunc.pas)
- [Setup.UninstallLog.pas](https://github.com/jrsoftware/issrc/blob/main/Projects/Src/Setup.UninstallLog.pas)
- [Compiler.SetupCompiler.pas](https://github.com/jrsoftware/issrc/blob/main/Projects/Src/Compiler.SetupCompiler.pas)
- [Compiler.CompressionHandler.pas](https://github.com/jrsoftware/issrc/blob/main/Projects/Src/Compiler.CompressionHandler.pas)
- [Shared.SetupSectionDirectives.pas](https://github.com/jrsoftware/issrc/blob/main/Projects/Src/Shared.SetupSectionDirectives.pas)
- [Official Inno Setup source](https://github.com/jrsoftware/issrc)
- [Official archived releases](https://files.jrsoftware.org/is/)
- [InnoUnpacker/innounp](https://github.com/jrathlev/InnoUnpacker-Windows-GUI)
- [Inno Setup version history](https://jrsoftware.org/files/is6-whatsnew.htm)
- [Shared.SetupTypes.pas](https://github.com/jrsoftware/issrc/blob/main/Projects/Src/Shared.SetupTypes.pas)
- [Official Inno Setup help](https://jrsoftware.org/ishelp/)
- [Inno 7.2.0-preview-1 structures](https://github.com/jrsoftware/issrc/blob/is-7_2_0_0/Projects/Src/Shared.Struct.pas), [compiler](https://github.com/jrsoftware/issrc/blob/is-7_2_0_0/Projects/Src/Compiler.SetupCompiler.pas), and [builder installer script](https://github.com/jrsoftware/issrc/blob/is-7_2_0_0/setup.iss)
- [Compiler.ScriptCompiler.pas](https://github.com/jrsoftware/issrc/blob/main/Projects/Src/Compiler.ScriptCompiler.pas)
- [Setup.ScriptRunner.pas](https://github.com/jrsoftware/issrc/blob/main/Projects/Src/Setup.ScriptRunner.pas)
- [Setup.ScriptFunc.pas](https://github.com/jrsoftware/issrc/blob/main/Projects/Src/Setup.ScriptFunc.pas)
- [Setup.MainFunc.pas](https://github.com/jrsoftware/issrc/blob/main/Projects/Src/Setup.MainFunc.pas)
- [Setup.Install.HelperFunc.pas](https://github.com/jrsoftware/issrc/blob/main/Projects/Src/Setup.Install.HelperFunc.pas)
- [IFPSTools.NET / IFPSLib](https://github.com/Wack0/IFPSTools.NET)
- [Inno Setup constants](https://jrsoftware.org/ishelp/topic_consts.htm)
- [Setup.WizardForm.pas](https://github.com/jrsoftware/issrc/blob/main/Projects/Src/Setup.WizardForm.pas)
- [Setup.Install.pas](https://github.com/jrsoftware/issrc/blob/main/Projects/Src/Setup.Install.pas)
- [Setup.Uninstall.pas](https://github.com/jrsoftware/issrc/blob/main/Projects/Src/Setup.Uninstall.pas)
- [Inno Setup uninstall directives](https://jrsoftware.org/ishelp/topic_setup_uninstallable.htm)

### Sources for historical layouts

The official repository describes the current structure and retains source history. Official archived builders provide producer-grounded samples. InnoUnpacker/innounp's `StructList` records the practical compatibility identities needed for old installers.

Historical validation should use at least one installer built by the relevant producer generation. Version resources and filenames alone cannot prove that a structure transition was exercised.
