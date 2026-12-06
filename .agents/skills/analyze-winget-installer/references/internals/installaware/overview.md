# InstallAware parser internals

This reference supports parser implementation and review. For installer analysis and manifest authoring, use the [InstallAware workflow](../../families/installaware/workflow.md).

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

The current implementation reads a standard 7z archive in a PE overlay, exposes nested installer paths, and projects PE version and execution-level evidence. It does not decode the InstallAware project language or emulate its installation logic.

## Binary structure

The supported InstallAware parser recognizes standard 7z archives embedded in a PE launcher and requires InstallAware-specific project entries inside the archive.

```text
PE setup launcher
`-- one or more embedded 7z ranges
    +-- 37 7A BC AF 27 1C          7z signature
    +-- 7z catalog
    +-- mia.lib / *.mia            project evidence
    +-- _setup.exe / resources     nested setup logic
    `-- data/ and payload entries
```

Each 7z candidate is opened as a bounded archive and ranked by structured entry evidence. The parser does not claim an undocumented InstallAware header around the standard archive. PE requested-execution-level and version resources are separate supporting layers. Nested MSI/EXE files must be routed independently.

## Detection invariants

The information reader considers archive entries such as `mia.lib`, `.mia` paths, `_setup.exe`/`_setup.res`, and `data/` when selecting a readable archive. The registered `Test-InstallAwarePluginStructure` probe is stricter: its result must contain `mia.lib` or a `.mia` project filename. A generic 7z data directory or setup filename alone does not confirm the plugin family.

## Metadata projection

Display name, version, and publisher come from PE resources. An explicit `requireAdministrator` manifest yields an inferred machine scope with a diagnostic. Other execution levels do not establish a user scope. ProductCode, UpgradeCode, default install location, and whether a visible ARP entry is written remain null.

`ExtractedFiles` lists paths from the catalog; it does not mean those files were exported. `NestedInstallerFiles` and `MsiPayloads` identify candidates for independent analysis. `RegistryWrites` is currently empty, so the returned association lists do not establish the absence of runtime protocols or extensions.

## Bounds and malformed input

Discovery considers at most 16 embedded archive ranges, each no larger than 8 GiB, beginning in the validated PE overlay. Extraction defaults to all members, collision prompting, and 16 GiB of selected expanded output through the shared exporter. Catalog and provider limits remain separate from this output budget.

## Performance considerations

Discovery, catalog enumeration, PE metadata, and extraction use separate operations. Extraction reopens the selected range; it does not reuse a caller-visible analysis context. Payloads stay unexpanded during the basic information read.

## Known gaps

Project-script interpretation, precise ARP ownership, custom scope selection, associations, and nested switch forwarding remain unresolved. Selecting an embedded MSI from its extension alone would not establish which payload owns the visible product entry.

## Implementation mapping

- Modules/Dumplings.Plugins/Plugins/Installer.InstallAware/Libraries/Installers/InstallAware.psm1
- Modules/Dumplings.Plugins/Plugins/Installer.InstallAware/Libraries/Installers/InstallAwarePlugin.psm1 for plugin-level confirmation.

## Representative fixtures

Use generated malformed fixtures and the behaviorally distinct real installers cited by the focused tests and family workflow.

## Source references

- [Current archive and PE reader](../../../../../../Modules/Dumplings.Plugins/Plugins/Installer.InstallAware/Libraries/Installers/InstallAware.psm1)
- [Strict plugin probe](../../../../../../Modules/Dumplings.Plugins/Plugins/Installer.InstallAware/Libraries/Installers/InstallAwarePlugin.psm1)
