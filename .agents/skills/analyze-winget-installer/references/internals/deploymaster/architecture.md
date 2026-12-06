# DeployMaster architecture

See the [family overview](overview.md) for supported formats and source references.

## Binary structure

### Physical families

Classic 2.5.x media stores a BZip2 runtime followed by length-prefixed zlib records directly in the PE overlay. Locator-based 6.x and later media stores a fixed locator at absolute file offset `0x80`, raw-LZMA runtime cores and data blocks, parallel payload tables, and a logical file length that may precede an Authenticode certificate table. DeployMaster 3.x through 5.x remains unclassified because no durable fixture establishes either grammar.

The runtime-core architecture and the application architecture are separate. A 32-bit launcher can install an x64 application, while mixed media contains both x86 and x64 runtime and payload routes. The parser reports `InstallerArchitecture`, `ApplicationArchitectureMode`, `ApplicationArchitectures`, and per-file applicability independently.

## Parsing behavior

### Producer pipeline

DeployMaster Builder compiles a `.deploy` project into a native setup stub, one or two architecture-specific runtime cores, declarative metadata, auxiliary resources, application payloads, and generated uninstaller templates. The project file is authoring input and is not required by the installed setup. Runtime behavior must therefore be recovered from the compiled package structures without inferring it from builder UI labels or the packaged application's PE version.

```text
.deploy project
+-- package identity and destinations
+-- application files and components
+-- registry, file-type, shortcut, and completion operations
+-- prerequisites and update policy
+-- scope, platform, portable, and expiration settings
`-- optional support DLLs
        |
DeployMaster Builder
        |
        `-- setup.exe
            +-- native launcher
            +-- architecture-selected setup runtime core
            +-- compiled metadata and payload catalog
            +-- application payloads
            `-- generated UnDeploy template(s)
```

### Runtime layers

The outer setup stub locates and validates the package, selects a runtime core, evaluates scope and architecture, reads the compiled records, installs files, applies system operations, launches configured prerequisites or completion programs, and registers the generated uninstaller. The uninstaller later replays `Deploy.log`. It does not reconstruct the project from the original setup.

```text
outer setup stub
+-- package locator or classic overlay discovery
+-- runtime-core selection and decompression
+-- command-line and elevation routing
+-- metadata interpreter
+-- payload extraction
+-- registry, shortcut, association, and prerequisite actions
`-- Deploy.log creation and ARP registration

installed state
+-- application files
+-- UnDeploy.exe or UnDeploy64.exe
+-- Deploy.log or an indexed DeployN.log
+-- built-in and explicit registry writes
`-- optional effects from support DLLs and child installers
```

### Format history

#### Structural generations

| Route | Observed releases | Defining structure | Current status |
| --- | --- | --- | --- |
| `ClassicBZip2` | 2.5.3 through 2.5.5 | `BZh9` runtime member, `FFFFFFFF` boundary, length-prefixed zlib records, classic catalog and behavior streams | metadata, extraction, install tree, registry, associations, and 2.5.3 ARP implemented; prerequisites and completion remain unresolved |
| Unclassified | 3.x through 5.x | no durable artifact | rejected without assigning another generation's grammar |
| `Header66` | 6.0.1 through 6.1.2 | locator at `0x80`, 66-byte control header, legacy file table, delimited registry route, form-feed associations | implemented |
| `Header70` | 6.5.1 through 7.1.1 | 70-byte control header, Windows 10 bounds, opcode registry route, form-feed associations | implemented |
| `Header74` | 7.2.0 through controlled 7.7 output | 74-byte control header, Windows 11 bounds, package settings, current file table, conditional uninstall quoting | implemented |

Observed release ranges describe fixtures and do not select parser code. A package enters a route only when the corresponding offsets, runtime tuples, metadata boundaries, and catalog relationships validate without ambiguity.

#### Classic transition

Classic media has no package locator, expected logical file size, or raw-LZMA property block. The complete overlay is discovered from the PE image end, a bounded BZip2 runtime member, and a contiguous zlib record chain. The later locator family is therefore a new physical grammar (distinct from a small header revision).

Classic identity fields 7 through 10 mean display icon, readme, license, and x86 support DLL. Locator identity fields at the same positions mean readme, marked license, x86 support DLL, and x64 support DLL. Passing classic text to the locator decoder silently shifts metadata and is forbidden.

#### Locator header transitions

`Header66`, `Header70`, and `Header74` share normalized semantics but place scope, core tuples, language offset, and expiration fields at shifted positions. The catalog stores `Shift=-8`, `-4`, and `0` respectively. Windows 10 bounds appear in `Header70`; Windows 11 bounds and package settings appear in `Header74`.

Registry and association framing also evolved. Header66 uses a legacy delimited registry representation. Header70 and Header74 use the recursive opcode grammar. Archived 6.0 through 7.2 associations use form-feed-terminated Windows-1252 text, while current output uses length-prefixed UTF-8 and an explicit default-selection byte. Header74 can contain either association route, so the first bounded record selects the grammar (the header size alone is insufficient).

#### Runtime behavior boundaries

Header66 and Header70 construct uninstall commands with an unquoted executable path and a quoted log path. Header74 quotes each path only when that path contains a space. The route boundary is structural at Header74 (never inferred from a version string).

`/userall` is present in verified dual-scope Header70 and Header74 media and absent from Header66. `/noadmin` is present in inspected Header70 and Header74 cores and absent from Header66, whose relaunch path uses `/elevate /silent`. `/portable` was introduced in 7.5, but the parser reports it only when both the package settings and the bounded runtime token establish support.

#### Evidence discipline

The catalog records only layouts backed by archived or controlled media. Intermediate or future releases can use a known route when all structural invariants pass. An unknown header, a partially matching core tuple, or a conflicting catalog interpretation is rejected without assigning the nearest release.

### Builder and runtime model

DeployMaster Builder turns a project into a native setup runtime plus a compiled package. The distributed setup does not contain the original `.deploy` project as a document that can be reopened by the builder. Identity, destinations, components, files, registry operations, associations, prerequisites, completion actions, and update behavior instead appear in separate binary records consumed by the runtime.

The installer runtime performs four jobs that must remain separate during analysis: it selects the architecture-specific runtime and payload records, resolves project variables and scope, applies the component install tree and system operations, then creates a deployment log and uninstaller registration. A PE launcher therefore proves only the setup engine architecture. The selected runtime core and install-tree applicability flags describe which application payload is installed.

Two physical package families are known. Classic 2.x puts a BZip2 runtime and zlib records directly in the PE overlay. Locator-based 6.x and later puts an integrity-checked absolute locator in the PE headers and uses raw LZMA for runtime cores, metadata blocks, and payloads. DeployMaster 3.x through 5.x has no durable structural fixture and is not assigned either grammar.

## Metadata projection

### Identity domains

| Identity | Source | Purpose |
| --- | --- | --- |
| Runtime identity | outer PE product name, comments, and extracted core | family confirmation and optional feature inspection |
| Package identity | compiled form-feed identity record | display metadata, destinations, release date, URLs, and built-in ProductCode |
| Payload identity | file catalog and selectively inspected binaries | installed architecture and dependency evidence |
| ARP identity | built-in display-name key plus explicit Registry-tab writes | WinGet installed-package matching |
| Deployment identity | `Software\JGsoft\DeployIT` and `Deploy.log` | maintenance and uninstaller state |

The outer PE version is frequently the packaged application's version. It must not select a DeployMaster structural profile or be treated as the builder version.

## Limits and gaps

### Trust boundaries

The installer is untrusted binary input. Every offset, count, size, compressed range, checksum, file index, text encoding, destination, and recursive record is validated before allocation or extraction. A valid locator CRC authenticates only its declared package-control range; catalogued payloads retain separate size and CRC checks, and Authenticode remains an independent envelope.

Support DLLs, prerequisite installers, completion programs, and pre-uninstall programs cross the declarative boundary. Their presence and exact file indexes are reportable, but their side effects require separate static analysis or checkpointed VM validation. The parser never loads a support DLL or executes any extracted file.

## Representative fixtures

### Format coverage and evidence

The parser covers the sampled classic 2.x BZip2/zlib layout and the three locator-header layouts below. The release labels identify sampled media. Variant-specific evidence must pass the same content-based detection and bounds checks.

| Route | Verified runtime range | Primary discriminator | Support status |
| --- | --- | --- | --- |
| `ClassicBZip2` | 2.5.3-2.5.5 | `BZh9` runtime member followed by a contiguous length-prefixed zlib catalog | Partial because prerequisite and completion records remain unresolved |
| `Header66` | 6.0.1-6.1.2 | Unique 66-byte locator-header candidate and complete core/language ranges | Supported |
| `Header70` | 6.5.1-7.1.1 | Unique 70-byte locator-header candidate with Windows 10 bounds | Supported |
| `Header74` | 7.2.0-7.7.0 | Unique 74-byte locator-header candidate with Windows 11 and package-settings fields | Supported |

These version ranges describe cached fixtures (they are not dispatch conditions). The parser accepts a future or intermediate artifact only when one catalog route validates without ambiguity. DeployMaster 3.x through 5.x remains unclassified because no durable artifact establishes whether those releases use either known family.

Evidence labels in this reference separate four sources. Structural evidence comes from bounded records and selects parser routes. Controlled builder output assigns fields by changing one project option. Runtime decompilation establishes code paths such as uninstall quoting and URL fallbacks. VM evidence establishes installed registry state, files, elevation outcomes, and exit behavior for a concrete fixture. Product version resources are application-controlled and do not belong to any of these route selectors.
