# Actual Installer internals

This reference describes the compiled Actual Installer setup formats and runtime behavior consumed by Dumplings. Use the [Actual Installer workflow](../../families/actual-installer/workflow.md) for package analysis and WinGet manifest authoring.

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

### Current structural routes

| Route | Verified media | Container order | Metadata entry | Payload identity |
| --- | --- | --- | --- | --- |
| `Cabinet3` | 3.8 | metadata CAB first, then payload CABs | `setup.ini` | one payload CAB per ordered `[Files]` row |
| `Cabinet4` | 4.8 | metadata CAB first, then payload CABs | `aisetup.ini` | one payload CAB per ordered `[Files]` row |
| `Cabinet5` | 5.2 | payload CABs first, metadata CAB last | `aisetup.ini` | one payload CAB per ordered `[Files]` row |
| `Zip6Plus` | 6.6, 6.7, 8.0, 8.2, 8.3, 8.4, and 9.x configuration observed in current media | numbered payload ZIPs followed by metadata ZIP | `aisetup.ini` | decimal ZIP entry name equals `[Files]` key |
| `ZipExternalData` | source-backed synthetic route for documented Setup EXE + Data media | one metadata ZIP in the executable plus a caller-supplied companion archive | `aisetup.ini` | 7z paths preserve the source-directory tree below `<InstallDir>` |

Setup EXE + Data is also observed as a hybrid `Zip6Plus` file: controlled 9.6 output embeds numbered generated-uninstaller payloads and the metadata ZIP while moving application source files to the companion 7z. `FormatGeneration` describes the physical executable route; `MediaInfo.DataFileName` and `PackageType` describe the independent distribution mode. Supplying `CompanionFile` during information parsing adds that source tree to the installed payload catalog and permits bounded main-executable analysis.

Installed-state comparison shows that Cabinet5 and numbered-ZIP runtimes copy their selected generated-uninstaller helper unchanged for the verified 5.2, 8.0, and 8.4 media. This behavior is recorded as a route capability without inferring it from the helper filename. Older generated helpers and updater helpers remain metadata evidence unless a physical payload record maps them directly.

`ActualInstallerFormatCatalog.psd1` stores these routes. Add a route only when bounded fixture evidence proves a physical difference.

## Binary structure

[Container layouts and record framing](binary-format.md#binary-structure).

## Detection invariants

[Structural detection rules](parser-implementation.md#detection-route).

## Metadata projection

[Field sources and runtime evidence](metadata-model.md#metadata-projection).

## Bounds and malformed input

[Validation and extraction limits](parser-implementation.md#bounds).

## Performance considerations

[Operation reuse and performance notes](parser-implementation.md#performance-considerations).

## Known gaps

[Known gaps and unresolved behavior](parser-implementation.md#known-gaps).

## Implementation mapping

[Plugin files and implementation entry points](parser-implementation.md#implementation-mapping).

## Representative fixtures

[Fixture coverage and regression evidence](parser-implementation.md#coverage).

## Source references

- [Actual Installer variables](https://www.actualinstaller.com/help/installer-variables.html)
- [Actual Installer files and folders](https://www.actualinstaller.com/help/files-and-folders.html)
- [Actual Installer registry behavior](https://www.actualinstaller.com/help/registry.html)

- [Internet Archive captures of the download path](https://web.archive.org/web/*/http://www.actualinstaller.com/download/aisetup.exe)
- [Internet Archive captures of the older root path](https://web.archive.org/web/*/http://www.actualinstaller.com/aisetup.exe)
- [Microsoft Cabinet SDK structures](https://learn.microsoft.com/en-us/previous-versions/bb417343(v=msdn.10))
- [Actual Installer setup parameters](https://www.actualinstaller.com/help/setup-parameters.html)
- [Actual Installer commands](https://www.actualinstaller.com/help/commands.html)
- [Actual Installer command-line parameters](https://www.actualinstaller.com/help/command-line.html)
- [Actual Installer 64-bit installations](https://www.actualinstaller.com/help/64-bit-installation.html)
- [Actual Installer update installers and Product GUID behavior](https://www.actualinstaller.com/articles/how-to-create-update-installer.html)
- `Modules/Dumplings.Plugins/Plugins/Installer.ActualInstaller/Libraries/Installers/ActualInstaller.psm1`
- `Modules/Dumplings.Plugins/Plugins/Installer.ActualInstaller/Libraries/Installers/ActualInstallerFormatCatalog.psd1`
- `Modules/Dumplings.Plugins/Tests/Installers/ActualInstaller.Tests.ps1`
