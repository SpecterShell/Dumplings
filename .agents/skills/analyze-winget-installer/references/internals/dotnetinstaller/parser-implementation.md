# dotNetInstaller parser implementation

See the [family overview](overview.md) for supported formats and source references.

## Parsing behavior

### Detection

Normal detection requires a valid PE, exactly one bounded `CUSTOM/RES_CONFIGURATION` resource, a decodable XML document rooted at `configurations`, and valid structural limits. An explicit `-ConfigurationPath` can replace the primary document only when compiled dotNetInstaller runtime capabilities also identify the PE. Cabinet presence is not required for configuration-only media.

### Parse pipeline

1. Resolve and open the installer once.
2. Parse the PE layout and resource directory.
3. Decode the primary XML and resolve caller-supplied reference documents.
4. Classify cabinet resources into logical sets.
5. Project configurations, filters, components, commands, controls, checks, and downloads.
6. Resolve payload references against embedded and companion namespaces.
7. Extract and parse only configured nested MSI files.
8. Compose identity, modes, switches, ARP evidence, diagnostics, and unresolved fields.

`Open-DotNetInstallerContext` owns temporary cabinet staging and disposes it after the top-level operation. Detection skips staging. Information parsing and extraction enumerate each logical cabinet set once.

`Get-DotNetInstallerInfo` accepts `ConfigurationPath`, explicit `ReferencedConfigurationPath` documents, and `CompanionPath` inputs. It does not download missing reference XML or payloads. Nested MSI projection calls `Get-MsiInstallerInfo`; the selected MSI service's backend and transform limits still apply. Merely returning a component's command does not parse or emulate an EXE child.

### Extraction

`Expand-DotNetInstaller` extracts one matching name or all embedded files. Omitted `-Name` means all files. Companion files are copied only when explicitly supplied. Shared filesystem helpers resolve source and destination paths, enforce safe relative output, and apply `Prompt`, `Error`, `Skip`, `Overwrite`, or `Rename` only when a collision occurs. Internal callers use `Rename`.

The public extractor's default aggregate expanded-output limit is 4 GiB. This is independent of the compressed cabinet, reference-document, and companion-file limits below.

## Limits and gaps

### Diagnostics

Configuration reference failures identify the affected identity and installability fields. Missing or ambiguous payloads affect ProductCode and Apps & Features evidence. Outer mode support with unproven nested routes affects `InstallModes` and `InstallerSwitches`. Silent completion commands are risk diagnostics. Raw parser results remain scenario-neutral. Analyzer and manifest-update callers assign level and blocking policy.

### Bounds

| Input | Limit |
| --- | --- |
| one configuration document | 16 MiB |
| supplied reference XML aggregate | 64 MiB |
| reference documents | 1,024 |
| reference depth | 10 |
| XML elements per document | 65,536 |
| configurations per document | 1,024 |
| components, downloads, or controls | 16,384 each |
| `RES_CAB_LIST` | 4 MiB |
| cabinet resources | 4,096 |
| one cabinet resource | 1 GiB |
| total compressed cabinet input | 4 GiB |
| files per cabinet set | 65,536 |
| supplied companion files | 4,096 |

Shared PE, cabinet, archive, bounded-stream, and filesystem helpers add offset, size, checksum, traversal, duplicate-path, collision, and aggregate-output checks.

## Performance considerations

### Performance

PE resources and the primary XML are parsed once. Each selected reference document and companion MSI is parsed once. Runtime token scans exclude resource sections. Repeated locale or mode routes to one MSI share extraction and MSI database parsing. CodeMeter Runtime 9.10 contains fifteen command occurrences for one 182,786,040-byte MSI-bearing wrapper. The parser retains all occurrences while opening the MSI once.

## Representative fixtures

### Coverage

#### Supported capabilities

| Capability | Current support |
| --- | --- |
| structural detection | packaged resource route and explicit external-configuration route |
| configuration generations | grouped historical and ordered current XML |
| reference graph | caller-supplied files, deterministic resolution, cycles, depth, and schema mismatch |
| component types | MSI, MSP, MSU, EXE, CMD, and open-file |
| mode fallback | full, basic, and silent source selection |
| cabinet layouts | global/component, named/extensionless, and mixed sets |
| extraction | named/all embedded files plus explicit companions |
| nested MSI metadata | identity, scope, builder, visibility, architecture, associations, and install location |
| architecture/locale selection | positive and fully negated filters |
| switches | exact compiled capability profiles |
| diagnostics | configuration, payload, ARP, installability, and completion-command evidence |

#### Persistent fixtures

| Fixture | Route | Regression purpose |
| --- | --- | --- |
| historical 2007 launcher | `ConfigurationOnly`, `LegacyQuiet` | pre-schema quiet-only runtime and absent payload identity |
| historical 2008 launcher | `ConfigurationOnly` | second early runtime sample |
| official 2.3 packaged native sample | `PerComponentCabinetsNamed`, `RebootControl` | nested MSI, all three end-to-end modes, and silent completion command |
| official 2.3 packaged HTML sample | HTML launcher | shared resource and execution model |
| official 3.2.115 samples | current stable route | current configuration and cabinet behavior |
| Wibu-Systems CodeMeter Runtime 9.10 | `GlobalCabinetNamed` | large wrapper, repeated locale routes, one WiX MSI, and unproven nested unattended commands |

Synthetic tests cover historical aliases, reference cycles and missing files, duplicate basename ambiguity, command fallback, product checks, companion payload selection, extraction collisions, and architecture/LCID filters.

The official packaged 2.3 and 3.2 samples and CodeMeter Runtime return no unresolved metadata fields. Every XML attribute remains available in the raw `Attributes` map even when it does not warrant a typed projection. This avoids silently dropping uncommon UI, check, response-file, or execution settings.

#### Known boundaries

| Boundary | Current handling | Evidence needed to extend it |
| --- | --- | --- |
| target filesystem, registry, WMI, OS, and product state | preserve checks and conditions | VM state or a narrowly source-backed pure evaluator |
| downloaded payloads | return URL and destination evidence | caller supplies the exact trusted file |
| nested EXE, script, and open-file effects | retain command and payload evidence | nested parser or VM validation |
| response-file transformations | retain authored attributes | source-backed transform semantics and fixtures |
| completion commands | report selected command and risk | nested parser or VM validation |
| exact pre-schema runtime release | report structural and capability profiles | independent structured runtime identity |
| child exit-code propagation | no nonstandard success-code claim | source and VM evidence for the exact route |

These reflect runtime evidence boundaries; generic XML parsing itself is not missing. Do not emulate arbitrary component executables inside the dotNetInstaller parser.
