# QSetup architecture

See the [family overview](overview.md) for supported formats and source references.

## Parsing behavior

### Builder and runtime

QSetup Composer compiles a project into `Setup.txt`, packs that instruction stream and payload files as independent zlib records, and appends the records to a native setup engine. The generated executable can also delegate work to the Execution Engine, external files, split companions, or nested installers.

```text
Composer project
+-- package identity and scope policy
+-- ordered file and destination groups
+-- shortcuts, associations, registry, INI, XML, and environment operations
+-- requirements and dialog policy
`-- Execution Engine actions and conditions
        |
        `-- compile
            +-- Setup.txt
            +-- numbered physical payload records
            +-- native setup engine
            `-- footer, split metadata, and optional signature
```

The setup engine interprets `Setup.txt`. The record stream only stores bytes. A physical name such as `00021#Composer.exe` is not the installed path until ordered `SET_SUB_DIR` and `SET_COPY_FILES` directives map it to a destination.

### Runtime layers

```text
outer setup process
+-- validate media and optional companion parts
+-- resolve scope, architecture state, and path aliases
+-- evaluate requirements and dialogs
+-- copy mapped payload records
+-- apply built-in and explicit system operations
+-- execute stage-specific commands
`-- create generated uninstaller and optional ARP entry

nested ownership
+-- outer QSetup ARP and uninstaller
+-- prerequisite or nested MSI/EXE ARP entries
`-- application first-run effects
```

`ExecutedPayloads` must be reviewed before assigning all installed-state ownership to the outer setup. A child MSI can own the visible application entry while QSetup retains a bootstrapper entry, or a setup action can delegate most work to another executable.

### Format history

QSetup changed its overlay preamble, footer, action layout, and media options while retaining length-prefixed zlib records and a compiled `Setup.txt` instruction stream.

| Reported generation | Verified releases | Preamble | Footer | Execution layout |
| --- | --- | --- | --- | --- |
| `Legacy1-2` | 1.0 and 2.0 | records begin directly at the PE overlay | `Compact12` | `LegacyFourCommand` |
| `Legacy3-6` | 3.0 through 5.0 | version plus literal `||` and UTF-8 preamble | `Legacy74` | `LegacyFourCommand` |
| `Legacy3-6` | 6.0 | version plus literal `||` and UTF-8 preamble | `Legacy74` | `TransitionalFourCommand` |
| `Legacy7-11` | 7.0 through 11.0 | version, compression byte, and UTF-8 preamble | `Legacy74` | `ModernSixCommand` |
| `Modern12` | 12.0 | versioned preamble | `Modern74` with marker 1234 | `ModernSixCommand` |

#### Verified transition evidence

Archived builder media establish direct records through 2.0, the double-pipe preamble from 3.0 through 6.0, and the versioned preamble from 7.0 onward. QSetup 6.0 keeps the earlier container but introduces a 67-field Execution Engine record with modern condition descriptors, four command slots, shifted argument arrays, and seven observed tail fields. QSetup 9.1.0.6, 10.0.2.1, and 11.0.0.0 retain the legacy 74-byte terminal record and six-command Execution Engine layout, so the structural generation is `Legacy7-11` (replacing the former `Legacy7-8` label).

QSetup 12 introduces the marker-bearing 74-byte footer and verified split-kernel and companion media. Spanned concatenation and external non-SFX payloads are independent media routes; they do not map to specific version labels.

#### Uninstaller naming history

Explicit `SET_UNINSTALL_EXE_NAME` and exact compiled shortcut targets are authoritative in every generation. When both are absent, controlled evidence supports `UnInstall_<stamp>.exe` through QSetup 7 and `<media>_<stamp>.exe` in QSetup 12. The builder installers for 8.1, 9.1, 10.0, and 11.0 use explicit names, so they do not establish the blank-name rule for 8 through 11.

#### Compatibility policy

`FormatGeneration` describes the validated combination of preamble and terminal structure. `SET_COMPOSER_BUILD` and PE version resources are release evidence only. A later release may use an older structural route, and a wrapper can contain another QSetup package. The parser follows the bytes and reports nested routes independently.

### Builder and runtime model

QSetup Composer compiles a project into a native PE launcher, an ordered `Setup.txt` instruction stream, and individually compressed physical records. It can instead emit a split kernel plus an authenticated raw companion, external non-SFX payload files, or a byte-spanned setup. The original Composer project is not required at installation time. The Execution Engine reads `Setup.txt`, maps named records to destination folders, evaluates installation conditions, performs system operations, launches nested programs, and creates the configured uninstaller and Add/Remove Programs entry.

The PE launcher identifies the QSetup runtime, `SET_PROG_*` and `SET_COMPANY_*` directives identify the packaged application, and `SET_ADD_REMOVE_PROGRAMS_DISPLAY_NAME` identifies the uninstall key and visible ARP name. These three identities must not be conflated. Physical record names form a fourth namespace: `00021#Composer.exe` can install as `Composer.exe` under a destination selected by an earlier `SET_SUB_DIR` directive.

The setup launcher commonly remains x86 while `SET_ALLOWED_OS` selects QSetup's 64-bit setup state or the payload contains x64 binaries. The outer PE architecture is therefore runtime evidence and does not determine application architecture. The parser selectively materializes the configured main executable and at most 64 adjacent DLL or .NET sidecar files under a shared byte limit, then reports payload architecture and dependency evidence separately from the launcher.

## Metadata projection

### Identity domains

`SET_COMPOSER_BUILD` identifies the producer build. `SET_PROG_NAME`, `SET_PROG`, and related directives identify the package. `SET_ADD_REMOVE_PROGRAMS_DISPLAY_NAME` controls the built-in uninstall-key name. Physical record names identify compressed entries. The generated uninstaller has an independent name controlled by an explicit option, compiled shortcut, or generation-specific formula.

Compare these values; do not substitute one for another. A nested MSI code in `SET_MSI_CODES`, a prerequisite GUID, PE version metadata, or the Composer build is not the outer ProductCode.

## Limits and gaps

### Trust boundaries

The installer is untrusted input. Detection validates one preamble grammar, every adjacent record header, the exact terminal boundary, footer count and offsets, optional certificate framing, and a parsed `Setup.txt`. Marker strings do not establish the family.

Host-dependent conditions, external DLL calls, downloads, executable side effects, user choices, and application first-run behavior are runtime boundaries. The parser returns their command and condition evidence without executing them or borrowing state from the analysis host.
