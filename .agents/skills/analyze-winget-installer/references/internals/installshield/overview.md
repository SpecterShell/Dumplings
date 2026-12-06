# InstallShield internals

InstallShield is not one executable format. It is a long-lived family of authoring systems, build tools, launchers, installation engines, media databases, and scripting runtimes. Products built by different releases can share a launcher while using incompatible media or script formats. A modern wrapper can also carry an older compatibility runtime.

This reference describes the installation system itself. The [InstallShield workflow](../../families/installshield/workflow.md) covers WinGet authoring, and the shared [parser development workflow](../../parser-development/workflow.md) covers implementation and testing rules.

## Supported formats and variants

### System model

An InstallShield setup is easiest to understand as five independent layers:

```text
authoring project
  .ism database + scripts + source files + release settings
        |
        v
build output
  launcher + configuration + runtime + media catalog + payloads
        |
        v
bootstrap
  choose language/platform/package, check prerequisites, prepare runtime
        |
        v
installation engine
  InstallScript runtime, Windows Installer, or Advanced UI suite engine
        |
        v
installed state
  files, registry, services, shortcuts, product log, and ARP entries
```

Each layer has its own data model and version. They must be identified independently when comparing two media sets or reconstructing runtime behavior.

## Binary structure

[Container layouts and record framing](containers.md#binary-structure) and [proprietary media cabinets](media-cabinets.md).

## Detection invariants

[Structural detection rules](containers.md#parsing-behavior).

## Metadata projection

[Project fields and release evidence](project-model.md#parsing-behavior), [runtime lifecycle](runtime-lifecycle.md), [suite identity](advanced-ui.md#suite-identity), and [MSI registration](msi-custom-actions.md#arp-and-maintenance-ownership) belong to different layers. Do not use a selected MSI's identity as the outer suite's identity.

## Bounds and malformed input

[Validation and extraction limits](containers.md#limits-and-gaps).

## Performance considerations

Use the [shared performance guidance](../../parser-development/performance.md) when profiling the container, cabinet, or bytecode reader. Measure those operations separately.

## Known gaps

[Container and runtime gaps](containers.md#limits-and-gaps) are separate from the [selected-MSI partial route](containers.md#exact-msi-selection). The latter reads only a supported type-4 overlay and one MSI base database. It does not fall back to full extraction, open external media or infer the launch route of an Advanced UI suite.

## Implementation mapping

`Modules/Dumplings.Plugins/Plugins/Installer.InstallShield/Installer.InstallShield.psd1` maps the path-based family operations to `Libraries/Installers/InstallShieldNative.psm1`. Its factory in `Installer.InstallShield.psm1` registers the `Msi` partial field in `InstallShieldContainer.psm1`. `InstallShield.psm1` composes the full analysis with the container, Advanced UI, MSI interpretation and InstallScript modules. Release evidence comes from `Assets/InstallShieldReleases.psd1`; the managed cabinet, classic media and bytecode readers live under `Source/Managed`.

## Representative fixtures

### Coverage

InstallShield coverage is compositional. A setup is understood only when each physical layer has a route. Recognizing the builder release does not make an unsupported media or bytecode profile readable.

#### Structural coverage

| Layer | Covered structures | Current boundary |
| --- | --- | --- |
| Classic media | InstallShield 3 reusable engine, Setup30 footer catalogs, TTCOMP/Implode members, multipart media | An engine without its external package has no payload or product metadata to recover. |
| Proprietary cabinets | Major 0 and 5 legacy descriptors; ANSI and Unicode catalog profiles; split volumes, links, and Deflate | Optional registry and shell graphs have evidence at majors 22, 30, and 32. Each graph is decoded transactionally. A valid catalog above major 32 is reported as a partial future profile without claiming verified support for that release. |
| Bootstrap containers | External media, transformed InstallShield and ISSetupStream overlays, optional zlib payloads, PackageForTheWeb cabinets | Downloaded or generated child payloads remain outside the static file. |
| InstallScript | Old INS event/action records, OBS, aLuZ, kUtZ, bounded scrambling, function catalogs, typed instructions | Unknown actions and runtime calls remain opaque and never receive guessed semantics. |
| OBL and OBS | `pOdA` member catalogs; bounded member ranges; OBS headers, prototypes, external variables, member-local address fixups, basic blocks, and selected-member decoding | OBL is a build-time library and carries no catalog-level symbol-linkage map. Analyze the final linked INX for installer behavior. |
| Windows Installer | Basic MSI, InstallScript MSI, embedded ISSetup custom actions, package selection from Setup.ini | Windows Installer runtime behavior, native custom actions, and target-machine conditions still need VM evidence. |
| Advanced UI | Suite identity, package and parcel catalogs, operations, conditions, transactions, nested command lines | Custom extensions, downloaded parcels, runtime callbacks, and interactive choices remain unresolved. |
| Prerequisites | PRQ metadata, typed install-condition clauses, three-valued evaluation over caller-supplied registry/file/package facts, OS `All`/`Any` aggregation, command lines, privilege settings, ordered references | Unknown comparison codes, locale-sensitive CSD ordering, and prerequisite payload behavior remain dynamic. |

#### Release evidence

Runtime resources, structured `EngineVersion`, MSI Summary Information, Advanced UI namespaces, and structured `.ism` schemas can identify a release. Schema coverage intentionally has gaps where no official project has established a value. An unmapped schema is returned as raw evidence and is never assigned to the nearest year.

Exact commercial editions such as Premier, Professional, Express, or Standalone Build usually do not survive in shipped media. The installation model and runtime release are useful. Guessing the purchased SKU is not.

#### InstallScript semantic coverage

The bounded interpreter follows source-backed assignments, arithmetic, calls, branches, handlers, references, selected registry and shell APIs, process and file operations, response-backed dialogs, and MaintenanceStart defaults. It does not invoke imported code.

- Old INS is sequential, so an action whose source-backed framing table marks it as generation-dependent stops the affected event to avoid a guessed resynchronization. The archived InstallShield 5 Professional setup decodes all 4,510 actions without taking this fallback.
- Native DLL exports, COM objects, runtime properties, and target-state queries can change control flow or system effects. Those paths require inspection of the dependency or VM validation.
- Unknown modern actions and member-local OBS fixup types remain structural evidence when their runtime semantics have not been grounded.

#### Other project outputs

InstallShield can author MSP patches, MST transforms, merge modules, QuickPatch projects, DIM repositories, objects, and web parcels. The InstallShield parser does not provide top-level execution models for those outputs. Use the [MSI readers](../msi-wix/overview.md#supported-formats-and-variants) for the MST and MSP evidence they support. An authored reference to a parcel or patch does not imply that its format can be decoded.

Patch applicability, transform selection, merge-module consumption, and QuickPatch target baselines depend on an installed product or consuming build. Static parsing can report their metadata but cannot prove an installation route without that context.

#### Fixture coverage

The regression suites use synthetic malformed and layout cases alongside specific archived or controlled fixtures. `InstallShield.PartialMsi.Tests.ps1` compares decoded bytes and selected metadata for one cached InstallShield 2026 R1 output locally and over loopback HTTP. `InstallShield.AdvancedUI.Tests.ps1` has archive-dependent cases for the `2012.2` and `2013` namespaces. `InstallShieldInstallScript.Structure.Tests.ps1` checks selected members in cached 11.5 and 2026 builder libraries. The opt-in AVer case in `InstallShield.RealFixtures.Tests.ps1` asserts the selected MSI's 435,532,288-byte length and identity (it does not measure a memory ceiling).

The fixture set does not establish support for every builder or output mode between those releases. In particular, the future-major classification test supplies preconstructed partial evidence and does not decode real major-33 media. The archived old INS case does not exercise an action marked with unresolved generation-dependent framing.

The archived InstallShield 5 Professional distribution grounds the pre-digest descriptor, single-file catalog, legacy compression, old INS, and runtime-stub transitions. The archived InstallShield Professional 6.10 media grounds uppercase external-media discovery, the family-1 ANSI catalog, numbered-volume resolution, selected payload extraction, and a complete aLuZ program while demonstrating that old optional descriptor fields must not be interpreted through the modern registry/shell layout. The InstallShield 8 item contains `ISScript.zip` without a complete builder and is therefore useful for runtime and custom-action comparison only (controlled project generation is unsupported). The cached 2012 Spring and 2013 distributions ground the point-release and year-only Advanced UI namespace forms. The 2014 and 2015 distributions remain optional controlled-builder sources for matched outputs when a new structural difference is observed; marketing-year coverage alone does not justify adding fixtures.

Internet Archive items are community-uploaded fixture sources and are no substitute for authoritative format specifications. Verify downloaded hashes, signatures, PE/MSI metadata, and generated output against source-backed structures. Cache only builder inputs and minimal generated fixtures needed by tests. Exclude license keys, cracks, activation utilities, and unrelated archive contents.

## Source references

- [Unshield](https://github.com/twogood/unshield) for proprietary cabinet catalogs, descriptors, volumes, links, transforms, Deflate framing, and historical profile behavior.
- [ISx](https://github.com/lifenjoiner/ISx) for InstallShield container identification and transformed setup payload behavior.
- [InstallShield documentation](https://docs.revenera.com/installshield/)
- [InstallShield 5 Professional archive](https://archive.org/details/IS5pro)
- [InstallShield Professional 2000 version 6.10 archive](https://archive.org/details/install-shield-professional-2000-v-6.10)
- [InstallShield 8 ISScript archive](https://archive.org/details/Installshield8)
- [InstallShield 2012 Spring archive](https://archive.org/details/install-shield-2012-sprpremier-comp)
- [InstallShield 2013 archive](https://archive.org/details/installshield-2013)
- [InstallShield 2014 archive](https://archive.org/details/installshield2014)
- [InstallShield 2015 archive](https://archive.org/details/is2015)
- [InstallScript Decompiler](https://github.com/jte/installscript-decompiler)
- [ISx](https://github.com/lifenjoiner/ISx)
- [Unshield](https://github.com/twogood/unshield)
- [setup30](https://github.com/ostrich/setup30)

- Format implementations and research: [ISx](https://github.com/lifenjoiner/ISx), [setup30](https://github.com/ostrich/setup30), [Unshield](https://github.com/twogood/unshield), and [InstallScript Decompiler](https://github.com/jte/installscript-decompiler).
- Release research: [historical InstallShield releases and documentation](https://zzz.buzz/notes/links-to-installshield-downloads-and-documentation/) and the [schema-version mapping discussion](https://stackoverflow.com/questions/29690042/find-installshield-version-used-for-creating-an-ism-file).
- Official runtime and authoring documentation: [InstallShield documentation](https://docs.revenera.com/installshield/), [Setup.ini](https://docs.revenera.com/installshield/helplibrary/SetupIni.htm), [InstallScript language reference](https://docs.revenera.com/installshield/LangRef/Langref.htm), and [Advanced UI overview](https://docs.revenera.com/installshield26helplib/helplibrary/SteOverview.htm).
- Windows Installer: [CustomAction table](https://learn.microsoft.com/en-us/windows/win32/msi/customaction-table), [action sequencing](https://learn.microsoft.com/en-us/windows/win32/msi/sequencing-actions), and [MSI summary properties](https://learn.microsoft.com/en-us/windows/win32/msi/summary-information-stream-property-set).

See the Prerequisite Editor, administrative-privilege, and execution-level references collected in [the overview](#source-references).

Source grounding for this page includes official InstallShield 11.5 and 2026 builder projects, XML project samples, InstallShield framework and runtime source distributed with the builder, and the links collected in [the overview](#source-references).

This lifecycle is grounded in the official IFX/ISRT source and sample projects distributed with InstallShield 11.5 and 2026, plus the official documentation linked from [the overview](#source-references).

Release mappings and historical references are collected in [the overview](#source-references). Structural details are grounded in official builder output and the format references listed there.
