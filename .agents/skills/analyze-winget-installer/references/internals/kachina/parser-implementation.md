# Kachina parser implementation

See the [family overview](overview.md) for supported formats and source references.

## Parsing behavior

### Detection

Strong detection requires a valid PE, a bounded Kachina TLV sequence after the PE image, exactly one configuration record, strict JSON, and non-empty `appName`, `publisher`, `regName`, and `exeName`. Indexed media must begin with `\0CONFIG` or `\0INDEX`, and each compact-index entry must match a sequential TLV boundary. Marker strings alone are rejected.

### Parse pipeline

1. Resolve and open the PE once.
2. Locate the final mapped PE boundary and candidate TLV sequence.
3. Parse the DOS pre-index when present.
4. Sequentially validate every TLV and decode control JSON.
5. Cross-check compact-index entries without dropping appended records.
6. Map metadata paths to payload hash records and patch records.
7. Selectively extract the main executable and adjacent PE files for architecture and dependency analysis.
8. Compose ARP, scope, switches, system effects, diagnostics, and unresolved fields.

### Extraction

`Expand-KachinaInstaller` expands every installed payload file when `-Name` is omitted. It can export raw control, patch, and prerequisite records with `-RawEntries`. Normal extraction also reconstructs updater and uninstaller executables. Internal analysis extracts only the main executable and relevant adjacent libraries to a temporary directory.

Payload files are streamed through bounded Zstandard decompression to the selected output path. Expected length and MD5 or XXH3-128 are checked, and a failed output is deleted. This is per-file validation and does not provide an atomic transaction for the whole destination tree. Several metadata paths can reuse one verified record. Each output path is validated independently. Path traversal, duplicate output, excessive entries, excessive bytes, recursion, and collision behavior use the shared extraction infrastructure.

HDiff records remain available through `Get-KachinaPatchCatalog` and raw extraction. They are not applied to a base installation and are not complete installed files. Normal extraction defaults to all payload names, 65,536 selected entries, and 16 GiB of expanded output.

## Limits and gaps

### Diagnostics

Container/index inconsistencies are metadata diagnostics. Unknown UAC strategy affects only scope and elevation. Missing source entries affect only source evidence. Config-only media affects display version and payload fields. Payload catalog, decompression, architecture, and dependency analysis messages affect their own fields without spilling into unrelated unresolved fields in the result.

Raw parser diagnostics have no workflow level. Detection, full analysis, manifest authoring, manifest update, and extraction resolve them through the shared scenario policy.

### Safety limits

The parser bounds configuration and metadata JSON, name length, record count, record length, index count, aggregate payload analysis, decompressed output, and generated executable length. Every offset and size is checked against the file before reading. Caller-owned paths are resolved before managed code access, and temporary analysis directories are removed in `finally`.

Current inspection limits include 4 MiB configuration JSON, 64 MiB each for metadata and compact-index data, 4,096-byte record names, 65,536 records, and at most 256 selected PE-analysis files totaling 512 MiB. These analysis budgets are separate from the public extractor's output budget. Their values describe the current implementation and do not reflect intrinsic limits of the upstream format.

## Performance considerations

### Performance

The installer is opened once per top-level operation. TLVs are indexed by name after one sequential scan. JSON control records are bounded and decoded once. Payload content is decompressed only for requested extraction or selective PE analysis. Runtime-package records and HDiff patches are catalogued without decompression or execution.

## Representative fixtures

### Coverage

#### Supported capabilities

| Capability | `LegacyScan` | `EarlyIndexed` | `Indexed` | `ConfigOnly` |
| --- | --- | --- | --- | --- |
| structural detection | yes | yes | yes | yes |
| configuration metadata | yes | yes | yes | yes |
| release metadata | yes when present | yes when present | yes when present | no |
| compact-index validation | not applicable | yes, including historical offset defect | yes | cleared pre-index only |
| payload catalog and extraction | yes | yes | yes | no embedded payload |
| MD5 and XXH3-128 verification | according to metadata | according to metadata | yes | not applicable |
| updater/uninstaller reconstruction | yes | yes | yes | yes from control prefix |
| ARP identity and scope variants | yes | yes | yes | identity known. Version waits for source metadata |
| runtime package catalog | appended records | appended records | yes | online/configuration evidence only |
| HDiff patch application | no | no | no | no |

#### Persistent fixtures

| Fixture | Route | Regression purpose |
| --- | --- | --- |
| AkashaNavigator 1.4.0 | current `Indexed` | MD5/XXH3 payload mapping, main PE analysis, two configured runtime packages, patches, reconstruction, and WinGet projection |
| BetterGI 0.40.0 | current `Indexed` | earlier production metadata with 229 payload paths and no configured runtime packages |
| BetterGI 0.63.0 | current `Indexed` | 1,628 payload paths plus embedded/downloadable .NET and VC runtime evidence |

Synthetic fixtures cover all four structural generations, both pre-index field orders, invalid offsets, config-only records, source catalogs, each UAC strategy, missing source URIs, runtime records omitted from the compact index, duplicate paths, traversal, collisions, decompression size mismatch, and hash mismatch.

All three production fixtures return no unresolved metadata fields. Their informational scope and prerequisite diagnostics describe supported runtime alternatives and do not indicate missing parser output.

#### Known boundaries

| Boundary | Current handling | Evidence needed to extend it |
| --- | --- | --- |
| HDiff patches | catalog old/new hash and patch record | independently licensed HDiff provider plus source-backed patch fixtures |
| config-only target data | return source and unresolved target fields | caller retrieves exact source metadata and payloads outside parser |
| source failover and hidden selection | preserve ordered source records | runtime network evidence |
| downloaded prerequisites | report configured package identifiers | exact downloaded artifacts and child-parser evidence |
| target directory state | return all UAC routes | VM evidence for selected `-D` path |
| first-run application effects | outside installer projection | after-first-run installed-state snapshot |
| exact builder release | report structural compatibility range | explicit structured release identity |

These limits should remain until a package requires the route and supplies deterministic source or fixture evidence. Implementing an updater, network client, or arbitrary prerequisite runner inside the parser would cross the static-analysis boundary.
