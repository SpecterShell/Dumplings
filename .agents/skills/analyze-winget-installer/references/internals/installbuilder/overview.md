# InstallBuilder internals

This reference set describes the compiled Windows installer structures and runtime behavior consumed by Dumplings. Use the [InstallBuilder workflow](../../families/installbuilder/workflow.md) for package analysis and WinGet manifest authoring.

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

### Current structural routes

| Route | Verified media | Project ownership | Installed payload |
| --- | --- | --- | --- |
| `LegacyMetakit` | InstallBuilder 3.6.0, 3.7.0, and recovered 4.5.3 media | `project.xml` is a Metakit-owned zlib record | Metakit `dirs[name:S,parent:I,files[name:S,size:I,date:I,contents:B]]` rows below `origindist` |
| `CookFS2` | JXplorer 3.3.1.2 and InstallBuilder 7.2.5, 8.2.0, 9.5.5, 16.1.0, 23.1.0, and 26.8.0 research media | Metakit-owned `project.xml`, or a bounded project record when no Metakit layout is found | CookFS2 logical files backed by stored, Deflate, BZip2, or source-backed LZMA pages |
| `ProjectRecord` | Synthetic and incomplete research evidence only | Bounded RFC 1950 project candidate without a readable Metakit catalog | No authoritative payload route |

An executable may contain more than one valid Metakit database. InstallBuilder 8.2.0 builder media has two. The parser selects a database by ownership of the required `project.xml` or `origindist` entry, regardless of its physical position.

The `ProjectRecord` label preserves metadata recovered from a bounded project stream without a Metakit layout or CookFS index. The extractor can export the recovered `project.xml`; this does not establish an application payload route or pass strict family detection.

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

[Known gaps and unresolved behavior](coverage.md#known-gaps).

## Implementation mapping

[Plugin files and implementation entry points](parser-implementation.md#implementation-mapping).

## Representative fixtures

[Fixture coverage and regression evidence](coverage.md#representative-fixtures).

## Source references

- [InstallBuilder project settings](https://releases.installbuilder.com/installbuilder/docs/installbuilder-userguide/project.html)
- [InstallBuilder variables](https://releases.installbuilder.com/installbuilder/docs/installbuilder-userguide/variables.html)
- [InstallBuilder actions](https://releases.installbuilder.com/installbuilder/docs/installbuilder-userguide/action.html)
- [InstallBuilder Windows behavior](https://releases.installbuilder.com/installbuilder/docs/installbuilder-userguide/_windows.html)
- [InstallBuilder changelog](https://installbuilder.com/changelog)

- [Archived InstallBuilder 3.7.0 media](https://web.archive.org/web/20060511074856id_/http://www.bitrock.com/installbuilder-3.7.0-windows-installer.exe)
- [Archived nominal 4.2.0 media](https://web.archive.org/web/20070816175458id_/http://www.bitrock.com/installbuilder-enterprise-4.2.0-windows-installer.exe)
- [InstallBuilder releases](https://releases.installbuilder.com/installbuilder/)
- [Metakit format overview](https://www.equi4.com/metakit/format.html)
- [Metakit source repository](https://github.com/jcw/metakit)
- [CookFS source repository](https://github.com/chpock/cookfs)
- [MIT CookFS extraction research](https://github.com/vpetrigo/bitrock-unpacker)
- [InstallBuilder payload extraction research](https://gist.github.com/NyaMisty/3d3b9a39fca463ca9e16628e96877b5c)
- [InstallBuilder downloads](https://installbuilder.com/download-step-2)
- [InstallBuilder user guide](https://releases.installbuilder.com/installbuilder/docs/installbuilder-userguide/)
- [Archived InstallBuilder 3.6.0 media](https://web.archive.org/web/20060419104749id_/http://www.bitrock.com/installbuilder-3.6.0-windows-installer.exe)
- [Archived InstallBuilder 8.2.0 media](https://web.archive.org/web/20120607082324id_/http://installbuilder.bitrock.com/installbuilder-enterprise-8.2.0-windows-installer.exe)
- [Archived InstallBuilder 9.5.5 media](https://web.archive.org/web/20150513id_/http://installbuilder.bitrock.com/installbuilder-9.5.5-windows-installer.exe)
- [InstallBuilder components](https://releases.installbuilder.com/installbuilder/docs/installbuilder-userguide/components.html)
- [InstallBuilder rules](https://releases.installbuilder.com/installbuilder/docs/installbuilder-userguide/_rules.html)
- [Legacy InstallBuilder loader research](https://gist.github.com/mickael9/0b902da7c13207d1b86e)
- [InstallBuilder parser module](../../../../../../Modules/Dumplings.Plugins/Plugins/Installer.InstallBuilder/Libraries/Installers/InstallBuilder.psm1)
- [InstallBuilder Metakit reader](../../../../../../Modules/Dumplings.Plugins/Plugins/Installer.InstallBuilder/Source/Managed/InstallBuilder/InstallBuilderMetakitReader.cs)
- [Parser development workflow](../../parser-development/workflow.md)
- [Parser performance guidance](../../parser-development/performance.md)
- [Parser contracts](../../parser-development/contracts.md)
- [InstallBuilder running the installer](https://releases.installbuilder.com/installbuilder/docs/installbuilder-userguide/_running_the_installer.html)
- [InstallBuilder unattended UI](https://releases.installbuilder.com/installbuilder/docs/installbuilder-userguide/_user_interface.html)
