# Astrum InstallWizard architecture

See the [family overview](overview.md) for supported formats and source references.

Astrum InstallWizard is a native setup compiler. The builder stores editable authoring state in an `.ai2` XML project, but generated media does not embed that project as its runtime model. The compiler writes a native setup engine followed by protected configuration records, installation-item groups, payload descriptors, payload streams, a generated-uninstaller stream, and a compact footer that joins those ranges.

## Binary structure

### Container variants

Normal media contains one complete logical Astrum setup. Tiny and tiny-verbose media wrap another complete Astrum PE in a bounded GZip member. Spanned 2.x media divides one logical byte address space between the setup EXE and explicitly ordered companion volumes. Authenticode signatures follow the logical Astrum ending and are not part of the payload catalog.

Every variant converges on the same parsed context: one validated format descriptor, one configuration profile, one installation-item table, one file catalog, and bounded payload ranges. Metadata always comes from the inner logical setup (never the wrapper).

## Parsing behavior

### Layer model

```text
authoring layer
+-- .ai2 XML project
+-- source files and resource files
+-- dialog choices, requirements, variables, and operations
`-- output-media settings
          |
          v compiler
distributed setup
+-- native PE runtime
+-- compiled configuration and operation tables
+-- installation-item and file catalogs
+-- stored or GZip payload members
+-- generated-uninstaller member
`-- footer, optional trailer magic, and optional signature
          |
          v runtime
installed state
+-- selected files and resources
+-- shortcuts, registry, INI, and text changes
+-- optional nested program effects
+-- generated uninstaller
`-- optional visible Apps & Features registration
```

The parser operates only on the distributed setup. Builder project intent is useful when deriving a field through controlled comparisons, but the compiled bytes remain authoritative because the builder can clamp unsupported values or omit inactive records.

### Runtime responsibilities

The native runtime validates its compiled configuration, resolves variables, evaluates conditions, selects installation-item groups, expands payloads, applies file and system operations at configured phases, creates the generated uninstaller when enabled, and executes nested programs. These responsibilities are physically interleaved in the configuration, so parser output keeps each operation family separate without flattening it into one guessed installed-state list.

Runtime state is a trust boundary. Registry-, INI-, file-search-, dialog-, timer-, and DLL-backed variables cannot be evaluated from the analysis host. The parser returns their source records and keeps dependent values unresolved. Literal `Nowhere` variables and the source-backed empty Registry/HKEY_CLASSES_ROOT fallback are deterministic and may be expanded recursively under cycle and depth limits.

### Format history

Astrum release identity and parser route are separate. Product version resources and application versions are author-controlled. The parser selects a route from footer length, trailer framing, self pointers, protected configuration, catalog boundaries, and record widths.

#### Verified sequence

| Structural profile | Verified builder media | Footer | File record | Distinguishing behavior |
| --- | --- | --- | --- | --- |
| `Legacy1` | 1.80, 1.83, 1.84, 1.90, 1.91.02, 1.91.51, 1.94, 1.95.4, 1.95.5 | `0xE8` | 60 bytes | legacy identity, no record conditions, no post-interactive table, opaque option tail |
| `Early2` | 2.01.50, 2.02.50, 2.04.20 | `0xEC` | 64 bytes | 2.x conditions and advanced resources with legacy identity framing |
| `Modern2` | 2.21.20, 2.22.30, 2.23.20, 2.24.00, 2.29.00, 2.29.50 | `0xEC` | 64 bytes | leading runtime word, duplicate internal identity fields, modern uninstaller fields, sparse option offsets |

The exact `Early2` to `Modern2` release boundary is not known because no cached fixture covers 2.04.20 through 2.21.20. A 2.x configuration selects `Modern2` only when the word at the fixed-metadata boundary satisfies the catalogued structural range. Otherwise it follows `Early2`.

#### Trailer evolution

Astrum 1.80 has the legacy no-magic ending. The 1.95.5 capture is the first available 1.x artifact with the later dual trailer magic, but availability does not prove that release introduced it. Both endings still select the `astrum-1` footer and `Legacy1` configuration route.

All verified 2.x media uses the dual-magic ending and the `astrum-2` footer. Later signed media places the PE certificate table after that logical ending. The security-directory file offset therefore bounds trailer search. A certificate is never scanned as configuration or payload data.

#### Command-line history

Archived version history says silent installation was introduced in Astrum 1.22. The compiled overlay does not preserve a trustworthy builder subversion independent of application metadata. Verified 1.80 through 1.95.5 runtimes contain a delimited `/SILENT` token in the native PE command-line table, and the parser uses that exact token as support evidence. A 1.x runtime without the token remains unresolved.

Astrum 2.x builder help documents `/silent`, `/AcceptLicense`, and success exit code `1`. `Early2` keeps the published claim that a User Information dialog blocks silent installation because no contradictory runtime test exists for that profile. Controlled 2.29.50 `Modern2` media proves the runtime skips the dialog under `/silent`, so a compiled dialog does not disable silent mode for that profile.

#### Structural compatibility policy

Observed release ranges document coverage. They are not allowlists. A future or intermediate setup may parse when every invariant of an existing route validates. A setup with a new footer length, record width, configuration discriminator, or catalog relationship must be rejected or represented by a new format-catalog entry. The parser must not select the nearest release by a version string.

#### Uncovered releases

No structurally distinct artifact before 1.80 or after 2.29.50 is currently available. Astrum 1.x spanned output is also absent. These are fixture gaps; do not generalize the 2.x logical-stream reconstruction or assign unknown footer fields.

### Builder and runtime model

Astrum InstallWizard Builder stores authoring state in an `.ai2` XML project, but a distributed setup contains a native runtime plus compiled binary tables without that XML document. The compiler serializes registry trees, shortcuts, INI and text edits, file operations, variables, interactive actions, package identity, option state, installation-item groups, and payload records into the overlay. The runtime consumes those structures directly.

The installed-state model has three layers. Configuration records describe intended operations and conditions. File records provide physical bytes and destination expressions. Runtime state supplies values that cannot be known statically, including registry- or INI-backed variables, detected files, dialog input, timers, external DLL results, and the actual elevation context. A parser may resolve the first two layers, but it must not replace the third with values from the analysis host.

Astrum's protected configuration is reversible obfuscation with integrity bytes (distinct from a secret-bearing encryption boundary). Decoding it does not execute project actions or deserialize an object graph. The parser reads primitive integers and Windows-1252 strings from a bounded byte array and traverses each compiled table under explicit count and depth limits.

## Metadata projection

### Identity domains

Astrum has independent application, ARP, and uninstaller identities. `ApplicationName` and `ApplicationVersion` are package metadata. The uninstall-key leaf is the WinGet `ProductCode`. The ARP `DisplayName`, `DisplayVersion`, and `Publisher` come from explicit registry values when present. The generated-uninstaller path comes from the compiled uninstaller setting and can differ from all three.

An application name must never substitute for an unresolved or absent uninstall-key leaf. A configuration can suppress ARP entirely, write a custom key, create several conditional candidates, or write an ARP command while disabling generated uninstallation.

## Limits and gaps

### Security boundaries

The protected configuration is reversible obfuscation plus integrity bytes (without cryptographic secrecy). Decoding it is safe only because the parser reads primitive bounded records and never executes the setup, invokes an embedded DLL, or deserializes an arbitrary object graph. Nested executables and external DLL calls remain explicit manual-validation evidence.

## Representative fixtures

### Format coverage and evidence

Astrum InstallWizard 1.x and 2.x append a compiled configuration, installation-item table, file records, and a compact footer to a native PE setup runtime. This document records only fields consumed or validated by Dumplings. Unknown fixed-tail fields and descriptor words retain observed names because assigning semantics without controlled evidence would make parser output unsafe.

Normal single-file media is verified from archived Astrum 1.80 through 2.29.50. Tiny, tiny-verbose, and spanned routes have controlled 2.29.50 fixtures. The parser distinguishes the physical `Legacy1`, `Early2`, and `Modern2` configuration profiles. These names describe record layouts and do not claim an exact builder release when the setup runtime does not expose one.

`AstrumInstallWizardFormatCatalog.psd1` stores the two overlay descriptors and three configuration profiles independently from parser code. Footer length selects `astrum-1` or `astrum-2`. Validated fields from that descriptor select `Legacy1`, `Early2`, or `Modern2`. Each descriptor owns its footer offsets, accepted trailer routes, file-record width, condition and registry framing, optional tables, container capabilities, process success codes, and validation invariants. Configuration profiles own identity framing, unattended-installation policy, and sparse option offsets. This keeps observed wire layouts auditable and prevents application-version strings from selecting a parser route.

Archived download-page and installer captures establish this observed runtime sequence: `Legacy1` in 1.80, 1.83, 1.84, 1.90, 1.91.02, 1.91.51, 1.94, 1.95.4, and 1.95.5. `Early2` appears in 2.01.50, 2.02.50, and 2.04.20. `Modern2` appears in 2.21.20, 2.22.30, 2.23.20, 2.24.00, 2.29.00, and 2.29.50. Each builder installer's compiled configuration carries its own application version, and those self-identities are the primary anchoring evidence. 1.83 and 1.91.02 are absent from the published version history, which jumps from 1.82 to 1.84 and from 1.91 to 1.91i, so they appear to be unlisted internal releases (unlikely to be history typos). This leaves the `Early2` to `Modern2` transition somewhere after 2.04.20 and no later than 2.21.20. The 1.95.5 capture is the first available 1.x fixture with the dual trailer magic. This observation does not claim that 1.95.5 introduced it.

Evidence labels in this reference have specific meanings. An observed field is stable across bounded artifacts but does not yet have a proved runtime meaning. A controlled field changed with one builder option while other project inputs stayed fixed. A decompiled behavior follows a bounded runtime code path. A VM-validated behavior was compared with installed files, registry state, and process exit code after restoring the checkpoint. Published documentation proves intended behavior but does not override contradictory compiled or live evidence.

| Statement type | Appropriate use | Insufficient use |
| --- | --- | --- |
| Structural invariant | Parser dispatch, range validation, and extraction | Exact builder release when the file does not record one |
| Controlled builder diff | Assigning a field or option meaning | Assuming the same offset in another configuration profile |
| Runtime decompilation | Command-line and control-flow behavior for that runtime route | Proving target-machine state without executing the route |
| VM comparison | ARP values, installed paths, exit codes, and elevation outcome for that fixture | Defining an untested generation-wide binary layout |
| Published builder help | Intended switches, project semantics, and UI choices | Replacing contradictory artifact evidence |
