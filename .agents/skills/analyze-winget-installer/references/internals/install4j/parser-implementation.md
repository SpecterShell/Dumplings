# install4j parser implementation notes

See the [family overview](overview.md) for supported formats and source references.

This page maps the shipped structures to Dumplings. User-facing parser commands and WinGet decisions belong in the [install4j package workflow](../../families/install4j/workflow.md).

## Binary structure

### Catalog routing

`Install4jFormatCatalog.psd1` assigns each generation a launcher, startup-file, content-table, payload, and configuration route. Readers dispatch through route maps without checking version thresholds while decoding records.

Markers select a descriptor when present. A complete markerless modern launcher is retained as structural evidence. The parser then decodes its bounded `i4jparams.conf` startup entry and resolves the generation from explicit `install4jVersion` data. The selected descriptor must use the already validated launcher route.

## Parsing behavior

### Detection order

1. Accept a complete standalone install4j configuration document for family analysis.
2. Parse the PE overlay with modern and legacy launcher routes.
3. Resolve a marker-backed descriptor when possible.
4. Parse catalog records and startup-file ranges.
5. Decode `i4jparams.conf` from launcher startup files first, then from a direct ContentCollector entry if no startup configuration parsed. An explicit catalogued version can select a descriptor when the launcher has not already selected one.
6. When neither a launcher nor a table is found, bounded strings can supply low-confidence family evidence or a complete embedded configuration document. They do not establish PE framing.

PE version strings do not select a generation. `Test-Install4jInstaller` reports whether `Get-Install4jInfo` succeeds, including standalone configurations and evidence-only results. The separate `Test-Install4jPluginStructure` in `Install4jPlugin.psm1` requires a valid PE and `WindowsSetupExecutable` evidence. Neither boolean guarantees a descriptor. `Get-Install4jFormatInfo` reports that separately as `IsSupported`. A ContentCollector table without a descriptor can still supply direct files, but does not enable nested payload decoding.

## Metadata projection

Product identity comes from `applicationId`. ARP ownership comes from `RegisterAddRemoveAction` or the catalogued legacy behavior. Scope is projected from privilege-action properties with confidence and supporting evidence. Associations come from explicit standard actions.

Missing dynamic values remain unresolved. PE product metadata is only a fallback for display fields; it never supplies ProductCode or builder generation.

### Static and dynamic evidence

The overlay can prove framing, startup-file names, embedded configuration, payload boundaries, and checksums. Configuration XML can prove literal product metadata and the presence of authored actions. It cannot execute arbitrary Java expressions, extension code, downloaded payloads, or target-state checks.

A literal `RegisterAddRemoveAction` is static ARP evidence. Its actual registry root can still depend on privilege acquisition. A custom action that writes an additional uninstall key is runtime evidence until its code is analyzed or the installer is validated in a VM.

## Limits and gaps

### Bounds and malformed input

The parser bounds parameter counts and strings, startup-file lengths, modern data ranges, CRC input, ContentCollector entries, cumulative payload ranges, LZMA output, ZIP entries, extraction paths, and collisions. `Expand-Install4jInstaller` returns the destination directory path as a string without listing extracted files. `-Name` defaults to `*`; `MaximumExpandedBytes` limits individual startup and direct files and each nested archive separately; it is never summed across the installer.

A future modern marker can reuse the latest catalogued modern route only after the launcher CRC and complete record-consumption checks pass. This is a launcher fallback and does not prove that its configuration schema or application payload can be decoded. An identifiable unsupported route retains evidence and lists metadata that could not be recovered.

## Performance considerations

Large payloads remain bounded streams. A direct ZIP is opened on its validated table range; the inline XOR and outer LZMA routes materialize a temporary decoded ZIP before selecting members. Extraction reopens the source as needed and closes the ZIP and source streams. The LZMA path removes its scratch ZIP in `finally`; the inline path reaches its removal scope after the XOR copy succeeds. Neither path rolls back earlier output files.

The catalog refactor reduced warm parsing of the 96,658,232-byte install4j 9.0.7 builder from a 437.16 ms median and 28,107,024 managed bytes to 373.36 ms and 19,637,816 managed bytes in the recorded local benchmark. These values are diagnostic baselines and do not act as CI thresholds.

### Analysis context

One top-level parse opens the installer once and builds this context:

```text
resolved source
+-- PE layout and version resource
+-- launcher probe and parameter maps
+-- startup-file ranges
+-- catalog descriptor
+-- ContentCollector table
+-- decoded configuration XML
+-- bounded fallback strings
`-- warnings and format evidence
```

Metadata projection and extraction consume that context. Format-independent PE, binary, CRC, LZMA, ZIP, path, and collision behavior stays in shared infrastructure.

## Representative fixtures

### Coverage

Coverage is measured by physical route and runtime evidence. Recognizing an install4j string or builder version does not make an unsupported payload route readable.

#### Implementation parity

| Capability | install4j behavior | Current implementation | Status and next work |
| --- | --- | --- | --- |
| Generation catalog | Windows media generations use distinct launcher, startup, content, and configuration routes. | One complete descriptor exists for generations 3 through 13. | **Implemented.** Add a descriptor only for a source-backed structural change. |
| Legacy launchers | Generation 3 uses 32-bit startup lengths; generation 4 uses 64-bit lengths. | Both parameter-map and startup-file routes are bounded and decoded. | **Implemented with official media.** |
| Modern marker-backed launchers | Generations 5-13 use a CRC-bounded overlay and often record a parameter-2000 marker. | CRC, maps, nested maps, startup order, and complete consumption are validated. | **Implemented with official and package media.** |
| Modern markerless launchers | Generated application media can omit parameter 2000 while retaining a complete modern block and versioned `i4jparams.conf`. | A CRC-valid, fully consumed launcher with one bounded configuration entry can select a same-route descriptor from explicit builder-version evidence. | **Implemented with controlled install4j 11 media.** |
| ContentCollector | Java-style descriptors map names to contiguous payload ranges. | Big-endian counts, modified UTF-8 names, lengths, and cumulative ranges are validated. | **Implemented.** |
| Configuration schemas | Generation 3, generation 4, and modern XML have different representations. | Three schema routes recover application metadata, selected actions, privilege settings, and associations. | **Implemented for observed standard objects.** Custom classes remain opaque. |
| ARP and scope | Registration and privilege actions determine visible identity and possible registry roots. | Application ID, standard registration, and privilege-dependent scope are projected with evidence. Machine-only and user-fallback action settings are covered by controlled media. | **Implemented for standard actions.** Runtime conditions and custom code require VM validation. |
| Generation-3 payload | `content.zip` is an XOR-transformed startup file. | Selective safe ZIP extraction is supported. | **Implemented with official media.** |
| Generation-4 payload | A catalogued `.000` LZMA stream expands to ZIP. | Bounded LZMA and selective ZIP extraction are supported. | **Implemented with official media.** |
| Modern payload | `0.dat` can be LZMA-compressed or contain a direct ZIP, as in ZAP and Qoppa PDF Studio. | A direct single-disk ZIP must have a central directory and end record consistent with the exact catalog range. The compressed path still requires a bounded output size. Both enforce member and extraction limits. | **Verified on LZMA and classic ZIP fixtures.** ZIP64 and split ZIPs are outside the direct path. |
| Pack200 members | Older Java payloads can contain Pack200 data. | Packed members can be exported but are not reconstructed. | **Not required for current metadata analysis.** |
| External/downloaded data | A setup can omit files acquired at installation time. | Local launcher and configuration metadata remain available. | **Partial by design.** Missing remote content cannot be reconstructed. |
| Architecture | Media can target x86, x64, and later ARM64. ARM64 configuration still records `bitness="64"`. | PE machine and configuration bitness are combined, so PE evidence distinguishes x64 from ARM64. | **Implemented and validated with controlled install4j 11 x86, x64, and ARM64 media.** |
| Bundled runtime evidence | Media can include a private runtime or require an installed Java release. | `general@jreVersion`, `general@minJavaVersion`, and the startup-file catalog are combined into explicit bundled-runtime evidence. Contradictions produce warnings. | **Implemented with paired install4j 11 bundled and runtime-independent media.** |
| Unsupported media diagnostics | Structurally identifiable media should preserve route evidence and explain missing metadata. | Unsupported media reports descriptor-selection failure and lists metadata blocked by absent configuration. | **Implemented for structural table and launcher routes.** Add format-specific warnings when new unsupported routes are observed. |
| Pre-3.x and unidentified forks | No complete supported route is established. | Media remains structurally unsupported with no nearest-guess fallback. | **Unsupported until reliable format evidence exists.** |
| Commercial edition | A license controls build capabilities without changing output structure. | No edition property is emitted. | **Not recoverable from media.** |

#### Highest-priority correctness work

1. Add external/downloadable-data media when a local metadata route differs from the current launcher and configuration paths.

#### Controlled-builder work

Additional fixtures should focus on generated application media; more builder installers add little new coverage:

- Paired bundled-runtime and runtime-independent x64 setups.
- x86 and ARM64 media when a future generation changes launcher or configuration behavior.
- Additional privilege or association actions only when their serialized class or defaults differ.
- Literal protocol actions when install4j introduces a standard protocol-specific bean.
- External/downloadable application-data media.

Builders and generated installers run only in the checkpointed Hyper-V VM. Generated fixtures are copied to the persistent sibling `Dumplings-TestFixtures` cache before host-side static analysis.

#### Fixture parity

| Route | Real coverage | Important addition |
| --- | --- | --- |
| Generation 3 | Official install4j 3.2.5 builder media and inline payload extraction. | Controlled application media if an archived licensed builder becomes practical. |
| Generation 4 | Official 4.1 and 4.2.8 builder media and `.000` extraction. | No addition unless another framing variant appears. |
| Generation 5 | Official 5.0.11 and 5.1.15 builder media. | Package media only if its route differs. |
| Generations 6-8 | Official 6.1.6, 7.0.12, and 8.0.11 builder media. | No addition unless configuration or payload behavior differs. |
| Generation 9 | Official 9.0.7 media with metadata and selective payload extraction. | Controlled scope or association output from the available builder. |
| Generation 10 | Official 10.0.9, ZAP, and Qoppa PDF Studio. | Add fixtures when framing or behavior differs. |
| Generation 11 | Official 11.0.5 builder media; paired markerless x64 media with and without Java 21.0.12; controlled x86, ARM64, user-fallback scope, and file-association media. | Add variants only for distinct serialized evidence. |
| Generations 12-13 | Official 12.0.5 and 13.0.2 builder media; PortSwigger covers generation 12 package behavior. `Install4j.CurrentBuilder.Tests.ps1` adds x64 cases for 13.1, 13.1.1, 13.1.2, 13.1.3, and 13.2, plus 13.2 ARM64. | Add application media only for a new route. |

`Modules/Dumplings.Plugins/Tests/Installers/Install4j.Tests.ps1` covers descriptor selection, startup CRC failures, markerless configurations, partial evidence, and selective archive extraction. The current-builder suite checks exact metadata and a selected file hash for its pinned artifacts. These cases do not establish compatibility for every build or edition in a catalog generation.
