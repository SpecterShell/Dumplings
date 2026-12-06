# MicaSetup architecture

See the [family overview](overview.md) for supported formats and source references.

## Parsing behavior

### Producer pipeline

MicaSetup distributes source templates; it does not provide a data-only setup compiler. MakeMica updates generated C# option assignments, copies application output into `publish.7z`, adds setup resources, compiles the WPF host, and rewrites assembly identity for the packaged application. The resulting EXE contains both the generic runtime and package-specific managed code.

```text
application publish directory
        |
        +-- archive as publish.7z
        |
MicaSetup source template
        +-- generated Pack/Option assignments
        +-- optional developer edits and handlers
        +-- language, license, certificate, and image resources
        |
        `-- C# compiler -> managed WPF setup.exe
```

This design gives package authors more freedom than formats with a closed declarative project model. The parser can interpret source-backed generated patterns, but it cannot assume that every method in the setup came from the upstream template.

### Runtime layers

The outer PE supplies the CLR metadata, generated configuration, WPF UI, elevation host, and managed resources. The `publish.7z` resource supplies application files. The `uninst.exe` resource supplies the uninstaller template when uninstaller creation is enabled. Application binaries may add first-run associations or services that are absent from the setup's generated option model.

```text
outer setup process
+-- command-line tokenization
+-- optional single-instance and temporary-path fork
+-- optional elevated relaunch
+-- WPF page flow and license presentation
+-- 7z extraction
+-- built-in shortcuts, ARP, PATH, firewall, certificate, and ACL effects
+-- optional generated uninstaller
`-- optional application launch

installed application
+-- files from publish.7z
+-- generated Uninst.exe or uninst.exe
+-- optional Uninst.dat
`-- possible first-run effects owned by the application
```

### Format history

MicaSetup retained the managed PE, generated CIL, WPF `.g.resources`, and nested `publish.7z` architecture from v1.0.0 through v2.5.6. Most changes add configuration and runtime behavior without introducing new container formats.

| First release | Change | Parser treatment |
| --- | --- | --- |
| 1.0.0 | `MicaSetup.Core.Pack` with `UsePack`; Pack implementation may be supplied through Costura references | `Pack`, v1 source-compatible route |
| 1.1.0 | `MicaSetup.Core.Option` replaces Pack while the host still uses `UsePack`; autorun property is misspelled `IsCrateAsAutoRun` | `OptionLegacy`; normalize the typo and accept the transitional host |
| 1.3.0 | Option moves toward the later v1 host shape | `OptionLegacy` |
| 2.0.0 | Source and UI reorganization without a new physical container | `OptionLegacy`; release major alone does not select a parser route |
| 2.0.1 | custom overlay cleanup handler | report handler presence; do not execute it |
| 2.3.1 | PATH modification option | project a PATH system effect |
| 2.3.3 | `IsUninstLower` | first `OptionModern` compatibility boundary |
| 2.3.7 | local Programs and roaming AppData path preferences | include both in manifest-safe location resolution |
| 2.5.1 | `CloseApplications` becomes an array | evaluate official object initializers with source defaults |
| 2.5.5 | `OverlayInstallRemovePatterns` becomes a string array | decode compiler-emitted literal arrays |
| after 2.5.6 on the untagged v2 branch | `SupportLanguages` and opt-in language/license packaging | prefer a resolved option, otherwise inspect packaged language dictionaries |

`FormatCompatibility` reports the verified source interval for a configuration schema. It does not prove the exact runtime commit in a distributed installer. A fork can copy an old Option type into a new build or add fields without changing the container.

#### Compatibility rules

Route selection requires structural configuration-host and resource evidence. Pack versus Option is determined from CLR type/member references and generated setter calls. Legacy versus modern Option is determined from schema members used by the artifact, including `IsUninstLower` and later path options. Assembly version is application data and cannot override these findings.

An unknown additive option does not invalidate the complete parser result. The parser retains supported assignments as evidence and reports unresolved behavior when it can affect installation. The `.resources` reader accepts runtime versions 1 and 2 and retains user-defined types as opaque metadata. A missing or ambiguous payload stream, unsupported resource framing, or incompatible generated host fails strict inspection.

### Release and configuration history

The repository history shows that MicaSetup has retained the same managed PE, generated CIL, WPF `.g.resources`, and nested `publish.7z` architecture from v1.0.0 through v2.5.6. Changes after v1.0 add compiled configuration and runtime behavior without introducing new container generations. The parser therefore dispatches on the configuration model and reports source-verified release bounds through `FormatCompatibility`. It does not infer an exact builder release from the packaged application's assembly version.

| First release | Structural or behavioral change | Parser treatment |
|---|---|---|
| 1.0.0 | `MicaSetup.Core.Pack` and `UsePack`; the Pack type is supplied through Costura references | `Pack`, source-compatible v1 route |
| 1.1.0 | `MicaSetup.Core.Option` replaces Pack while the host still calls `UsePack`; autorun uses the misspelled `IsCrateAsAutoRun` property | `OptionLegacy`; the typo is normalized to `IsCreateAsAutoRun`, and later releases move Option to the root namespace and adopt `UseOptions` |
| 2.0.0 | Source tree and UI are reorganized, but the generated configuration and WPF payload structure remain compatible | Still `OptionLegacy`; the release major is not a binary-format discriminator |
| 2.0.1 | Custom overlay cleanup handler | Handler presence is reported; arbitrary handler code remains unresolved |
| 2.3.1 | PATH modification option | Projected through `EnvironmentChanges` |
| 2.3.3 | `IsUninstLower` | First `OptionModern` release; changes generated uninstaller casing |
| 2.3.7 | Local Programs and roaming AppData path preferences | Included in manifest-safe install-location resolution |
| 2.5.1 | `CloseApplications` becomes an array | Official `CloseApplicationInfo` object initializers are projected with source defaults; arbitrary object construction remains unresolved |
| 2.5.5 | `OverlayInstallRemovePatterns` string array | Literal compiler-emitted arrays are decoded from CIL |
| after 2.5.6, untagged `v2` | `SupportLanguages` and opt-in language/license resource packaging | Prefer the resolved option; otherwise derive cultures from packaged BAML dictionaries |

## Metadata projection

### Identity domains

Assembly title, product, company, and version identify the packaged application because MakeMica rewrites them. Pack or Option values identify the configured setup behavior. Payload PE metadata identifies installed binaries. The ARP key derives from `KeyName` only when the built-in elevated registry path executes. These identities often agree, but they are not interchangeable evidence.

| Identity | Source | Use |
| --- | --- | --- |
| Application identity | assembly attributes and Pack/Option fields | display metadata and consistency checks |
| Setup configuration identity | `AppName`, `DisplayName`, `DisplayVersion`, `Publisher`, `KeyName` | built-in runtime behavior |
| Payload identity | selected main executable and sidecars | architecture and dependency evidence |
| ARP identity | elevated built-in registry gate or literal custom registry writes | ProductCode and Apps & Features matching |

### Format identity

MicaSetup v1 and v2 are managed .NET Framework WPF executables. The builder edits or regenerates C# configuration, compiles it into an installer, embeds the application archive and uninstaller in WPF resources, and replaces normal assembly identity with application identity. The installed payload is not physically adjacent to the PE overlay. It is a stream value nested inside a compiled `.resources` container referenced by CLR metadata. v1.0 keeps `MicaSetup.Core.Pack` in a Costura-managed dependency and references it from the outer assembly, while later builds define or reference `MicaSetup.Option` and configure it through `UseOptions`.

The managed reader identifies `Pack` from its type or property references. An Option schema with either `IsUninstLower` or `IsUseInstallPathPreferAppDataLocalPrograms` selects `OptionModern`. Other recognized Option schemas select `OptionLegacy`. Early v2 releases can use the legacy schema, so `BuilderGeneration` reflects schema compatibility and does not indicate the release major.

## Limits and gaps

### Trust boundaries

The installer assembly is untrusted input. The parser reads metadata through `PEReader` and `MetadataReader`. It never loads the target assembly, invokes its methods, or constructs its custom resource types. CIL evaluation is symbolic and bounded. Resource values are accepted only when their type and physical range are supported. The payload archive is opened through a bounded stream, and extraction applies the shared path, count, size, and collision controls.

Custom C# is an explicit boundary. A method call can read the registry, network, clock, architecture, or user interface and then assign an option. Unless the evaluator implements that exact pure operation and all operands are known, the result remains unresolved. The analyst should inspect available source or validate the concrete effect in a VM.
