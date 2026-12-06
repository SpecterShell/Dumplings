# NSIS internals

This directory explains how NSIS turns an `.nsi` script and source files into a Windows executable, how the executable locates and decodes its archive, how the compiled command stream runs, and how scripts create an uninstaller and Apps & Features registration.

The emphasis is the NSIS compiler, serialized format, and runtime. Details of the Dumplings reader are kept in [parser implementation notes](parser-implementation.md) and [coverage](coverage.md).

Use the [NSIS package workflow](../../families/nsis/workflow.md) when the immediate goal is a WinGet manifest.

## Supported formats and variants

The catalog describes official NSIS 1/2/3, Jim Park ANSI and Unicode, and NSISBI 3.x ABIs. These are format routes and do not give exact compiler identifications. Controlled regressions exercise NSISBI 3.03.1 all-in-one and sidecar media, and 3.12.3 MTW and split media. See [architecture and format history](architecture.md#parsing-behavior) and the [fixture matrix](coverage.md#fixture-parity).

## Binary structure

[Container layouts and record framing](binary-format.md#binary-structure).

## Detection invariants

[Structural detection rules](parser-implementation.md#parsing-behavior).

## Metadata projection

[Field sources and runtime evidence](metadata-model.md#metadata-projection).

## Bounds and malformed input

[Validation and extraction limits](parser-implementation.md#required-validation).

## Performance considerations

[Operation reuse and performance notes](parser-implementation.md#performance-considerations).

## Known gaps

[Known gaps and unresolved behavior](coverage.md#nsis-coverage-and-remaining-work).

## Implementation mapping

### Important source units

The official source is the primary specification for current NSIS output.

| Area | Source |
| --- | --- |
| Serialized structures and command enumeration | `Source/exehead/fileform.h` |
| Compiler state and target selection | `Source/build.h`, `Source/build.cpp` |
| Script parser and command emission | `Source/script.cpp`, `Source/tokens.cpp` |
| String controls and block serialization | `Source/fileform.cpp`, `Source/build.cpp` |
| Runtime startup and command line | `Source/exehead/Main.c` |
| Archive loading and decompression | `Source/exehead/fileform.c` |
| Command interpreter | `Source/exehead/exec.c` |
| Page and section lifecycle | `Source/exehead/Ui.c` |
| Plug-in ABI | `Source/exehead/plugin.c`, `Source/exehead/api.h` |
| Historical format detection | 7-Zip `CPP/7zip/Archive/Nsis` |

## Representative fixtures

[Fixture coverage and regression evidence](coverage.md#representative-fixtures).

## Source references

- [NSIS compiler targets](https://github.com/NSIS-Dev/nsis/blob/master/Source/build.h)
- [NSIS compiler output](https://github.com/NSIS-Dev/nsis/blob/master/Source/build.cpp)
- [NSIS runtime structures](https://github.com/NSIS-Dev/nsis/blob/master/Source/exehead/fileform.h)
- [NSIS runtime entry point](https://github.com/NSIS-Dev/nsis/blob/master/Source/exehead/Main.c)
- [NSIS plug-in runtime](https://github.com/NSIS-Dev/nsis/blob/master/Source/exehead/plugin.c)

- [NSIS script parser](https://github.com/NSIS-Dev/nsis/blob/master/Source/script.cpp)
- [NSIS serialized writer](https://github.com/NSIS-Dev/nsis/blob/master/Source/fileform.cpp)
- [NSIS compiler commands](https://nsis.sourceforge.io/Docs/Chapter4.html)
- [NSIS preprocessor](https://nsis.sourceforge.io/Docs/Chapter5.html)
- [NSIS archive loader](https://github.com/NSIS-Dev/nsis/blob/master/Source/exehead/fileform.c)
- [7-Zip NSIS format reader](https://github.com/ip7z/7zip/tree/main/CPP/7zip/Archive/Nsis)
- [NSISBI](https://sourceforge.net/projects/nsisbi/)
- [Official NSIS source](https://github.com/NSIS-Dev/nsis)
- [Official NSIS documentation](https://nsis.sourceforge.io/Docs/)
- [Jim Park Unicode NSIS](https://sourceforge.net/projects/nsisu/)
- [electron-builder NSIS templates](https://github.com/electron-userland/electron-builder/tree/master/packages/app-builder-lib/templates/nsis)
- [Tauri NSIS templates](https://github.com/tauri-apps/tauri/tree/dev/crates/tauri-bundler/src/bundle/windows/nsis)
- [nsProcess plug-in contract](https://nsis.sourceforge.io/NsProcess_plugin)

- [NSIS runtime command interpreter](https://github.com/NSIS-Dev/nsis/blob/master/Source/exehead/exec.c)
- [NSIS variables](https://nsis.sourceforge.io/Docs/Chapter4.html#variables)
- [NSIS language support](https://nsis.sourceforge.io/Docs/Chapter4.html#langstring)

- [System plug-in](https://nsis.sourceforge.io/Docs/System/System.html)
- [electron-builder payload extraction template](https://github.com/electron-userland/electron-builder/blob/master/packages/app-builder-lib/templates/nsis/include/extractAppPackage.nsh)

- [NSIS user-interface runtime](https://github.com/NSIS-Dev/nsis/blob/master/Source/exehead/Ui.c)
- [NSIS command-line usage](https://nsis.sourceforge.io/Docs/Chapter3.html)
- [NSIS silent installation](https://nsis.sourceforge.io/Docs/Chapter4.html#silent)
- [electron-builder 19.0.0 scope page](https://github.com/electron-userland/electron-builder/blob/v19.0.0/packages/electron-builder/templates/nsis/multiUserUi.nsh) and [install section](https://github.com/electron-userland/electron-builder/blob/v19.0.0/packages/electron-builder/templates/nsis/installer.nsi)
- [electron-builder silent machine-elevation fix](https://github.com/electron-userland/electron-builder/commit/661a6522520e9ea59549cb7e18986fcfb58e873a) and [22.14.9 changelog](https://github.com/electron-userland/electron-builder/blob/v22.14.9/packages/app-builder-lib/CHANGELOG.md)
- [electron-builder 26.15.3 scope page](https://github.com/electron-userland/electron-builder/blob/512a57ec9bcda593d3e0970bd2b9a33a63beeb57/packages/app-builder-lib/templates/nsis/multiUserUi.nsh), [assisted initialization](https://github.com/electron-userland/electron-builder/blob/512a57ec9bcda593d3e0970bd2b9a33a63beeb57/packages/app-builder-lib/templates/nsis/assistedInstaller.nsh), and [install section](https://github.com/electron-userland/electron-builder/blob/512a57ec9bcda593d3e0970bd2b9a33a63beeb57/packages/app-builder-lib/templates/nsis/installer.nsi)
- [electron-builder UAC plug-in operations](https://github.com/electron-userland/electron-builder/blob/512a57ec9bcda593d3e0970bd2b9a33a63beeb57/packages/app-builder-lib/templates/nsis/include/UAC.nsh)

- [NSIS registry documentation](https://nsis.sourceforge.io/Docs/Chapter4.html#registry)
- [NSIS uninstaller documentation](https://nsis.sourceforge.io/Docs/Chapter4.html#uninstaller)
