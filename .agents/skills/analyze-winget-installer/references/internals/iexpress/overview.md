# IExpress parser internals

This reference supports parser implementation and review. For installer analysis and manifest authoring, use the [IExpress workflow](../../families/iexpress/workflow.md).

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

The reader covers WExtract-style PE packages with named configuration and CAB resources. It records normal, post-run, administrator-quiet, and user-quiet commands separately. Recognition does not require an original SED project.

## Binary structure

IExpress/WExtract packages keep both configuration strings and one or more CAB files in named PE resources.

```text
WExtract PE stub
`-- .rsrc
    +-- RUNPROGRAM / POSTRUNPROGRAM  text command resources
    +-- ADMQCMD / USRQCMD            administrative/user command variants
    +-- other SED-derived settings  prompt and extraction behavior
    `-- CABINET*                     Microsoft CAB resources
        +-- 4D 53 43 46 ("MSCF")
        +-- folder/file catalog
        `-- compressed payloads

selected command -> script, EXE, or MSI from CAB catalog + configured arguments
```

PE resource RVAs are mapped through the section table, and each resource size bounds its CAB or text. Commands are associated with settings by resource names alone; neighboring strings are ignored. The configured command is execution evidence, while CAB entry order is only physical catalog order.

## Detection invariants

`Test-IExpressStructure` accepts the WExtract `OriginalFilename` or the `CABINET`/`RUNPROGRAM` resource pair, then requires at least one bounded `CABINET*` resource with an `MSCF` header and valid declared length. This plugin probe does not unpack the CAB. `Get-IExpressInfo` also reads the configuration and cabinet catalogs.

## Metadata projection

`Configuration` retains known text resources, with `<None>` normalized to null. `Commands` preserves each command's source without claiming that every quiet and normal variant runs in one invocation. `CabinetResources`, `NestedFiles`, and `ExecutedPayloads` identify the available children. Missing or unresolved commands produce structured `Diagnostics`.

The outer WExtract stub reports null product, scope, and install-location fields and `WritesAppsAndFeaturesEntry = false`. It does not inspect a child to establish that child's ARP entry or silent behavior.

## Bounds and malformed input

Known text resources are limited to 1 MiB each and exported CAB resources to 1 GiB each. `Expand-IExpressInstaller` defaults to all members, collision prompting, and 4 GiB expanded output passed to each cabinet export. Multiple `CABINET*` resources are processed separately, so that parameter is not one aggregate limit across the executable. Each temporary CAB is removed in `finally`.

## Performance considerations

The structural plugin probe uses bounded header reads. Full inspection temporarily exports each CAB to read its catalog, and extraction repeats inspection and resource enumeration before exporting selected files. It does not yet share one context between probing, metadata, and extraction.

## Known gaps

This parser only reads configuration and cabinet data; it does not emulate SED or runtime execution. Scripts, child installers, prompts, and command variants still require their own evidence. Unsupported CAB compression follows the shared cabinet backend contract.

## Implementation mapping

- Modules/Dumplings.Plugins/Plugins/Installer.IExpress/Libraries/Installers/IExpress.psm1
- Modules/Dumplings.Plugins/Plugins/Installer.IExpress/Libraries/Installers/IExpressNative.psm1 for the cheap plugin probe.

## Representative fixtures

The Microsoft Network Monitor fixture in `Tests/Installers/IExpress.Tests.ps1` checks command resources and cabinet entries. It does not prove unattended behavior for every WExtract package.

## Source references

- [Information and extraction reader](../../../../../../Modules/Dumplings.Plugins/Plugins/Installer.IExpress/Libraries/Installers/IExpress.psm1)
- [Structural plugin probe](../../../../../../Modules/Dumplings.Plugins/Plugins/Installer.IExpress/Libraries/Installers/IExpressNative.psm1)
- [IExpress fixture](../../../../../../Modules/Dumplings.Plugins/Tests/Installers/IExpress.Tests.ps1)
