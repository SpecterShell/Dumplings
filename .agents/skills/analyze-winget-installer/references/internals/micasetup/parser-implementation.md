# MicaSetup parser implementation

See the [family overview](overview.md) for supported formats and source references.

## Binary structure

### Payload extraction

The parser creates a bounded substream over the `publish.7z` resource and passes that range to SharpCompress without buffering the complete WPF resource or installer. A resolved constant `UnpackingPassword` is supplied to the archive reader, omitted from public option values, and redacted in option evidence. `PayloadDecryptionSucceeded` records a read from the first nonempty entry when a constant password is configured. It does not certify full extraction.

Payload inspection limits the catalog to 65,536 entries. Architecture and dependency analysis requires a unique match for the configured executable and selects at most 256 files including adjacent DLL and JSON sidecars, with a 512 MiB combined declared-size budget. Temporary analysis files are removed on a best-effort basis.

## Parsing behavior

### Detection

Strict detection requires a managed PE marked as executable (excluding DLLs), a Pack/UsePack, Option/UsePack, or Option/UseOptions configuration host, and exactly one matching WPF stream named `resources/setups/publish.7z` (case-insensitive). The probe checks the resource descriptor alone without reading its 7z body. A corrupt archive can pass detection and then yield `CanExpand=false` and diagnostics during inspection.

The reader never imports the installer assembly. `MicaSetupReader.cs` uses `PEReader` and `MetadataReader` to locate CLR structures, decode signatures, read method bodies, and map physical resource ranges. `MicaSetup.psm1` applies MicaSetup runtime semantics, archive analysis, ARP projection, diagnostics, and extraction.

### Extraction

`Expand-MicaSetupInstaller` resolves source and destination paths before managed I/O. Omitted `Name` selects all installed payload entries and the uninstaller if enabled and backed by a unique matching resource. The command returns `FileInfo` objects and defaults to 65,536 selected entries and 4 GiB of expanded output. `-RawResources` exports WPF stream and byte-array records instead. Public calls prompt only on a collision. Internal selective payload analysis uses `Rename`.

Normal extraction delegates path containment, collision handling, and bounded writes to Toolkit archive helpers. Raw resources and the separate uninstaller resource are copied from bounded ranges. Their output streams are disposed, but the resource writers do not roll back partial or earlier output. The dynamic-password check precedes both extraction modes, so it blocks raw resource export too. Disposing the archive and range releases ownership without promising to zero managed string storage.

## Limits and gaps

### Diagnostics

Raw parser diagnostics are context-neutral. Structural rejection throws from strict parser entry points. Unsupported CIL expressions, dynamic passwords, custom handlers, ambiguous scope, and payload analysis failures become structured diagnostics and unresolved fields. The calling workflow assigns severity for full analysis, manifest authoring, manifest update, or extraction.

`OptionEvidence` and `UnresolvedExpressions` are the review surface for generated CIL. `SystemEffects` groups typed effects without converting them into manifest fields. `RecommendedPackageDependencies` is advisory payload evidence and is never applied automatically.

### Limits

The managed reader is called with limits of 8,192 resources, 32,768 methods, and 250,000 instructions. It also bounds strings, arrays, switch tables, resource ranges, and recursion. The archive view is restricted to the resource's own byte range. Extraction and selective analysis add their own limits.

Malformed IL may yield partial configuration with a diagnostic when structural identity remains valid. An invalid PE, invalid CLR directory, out-of-range managed resource, malformed `.resources` table, missing payload stream, or incompatible configuration host rejects the artifact.

### Limits and malformed input

The nested `.resources` reader accepts runtime versions 1 and 2. Version 1 resolves bounded type-table indexes into known primitive or stream codes. Custom serialized resources are opaque descriptors and are never instantiated. Invalid resource ranges or missing host and payload identity reject inspection.

### Known gaps

- Arbitrary custom C#, dynamically computed option values, custom overlay handlers, and `RegistryKey` object flows are not emulated.
- Close-application details remain unresolved when code computes them through unsupported constructors, method calls, callbacks, or custom object types.
- Silent installation is not inferred from unfinished upstream command-line hooks.
- Builder patch versions cannot normally be recovered because packaged application versioning replaces builder assembly versioning.
- Kachina remains a separate installer family with its own implemented parser and route; no Kachina structure is accepted as MicaSetup evidence.

## Performance considerations

### One-pass ownership

`Get-MicaSetupInfo` opens the installer once. The managed reader returns detached metadata and physical resource ranges. The PowerShell layer opens a bounded view of `publish.7z`, builds the payload catalog, and materializes only the selected analysis files. A configured constant password adds a first-entry read check after catalog analysis.

Caller-owned streams remain open and have their positions restored. Parser-owned file and archive streams are disposed in `finally`. Temporary payload-analysis directories are removed before return, so public results contain detached paths and evidence with no handles into deleted storage.

## Implementation mapping

- `Modules/Dumplings.Plugins/Plugins/Installer.MicaSetup/Plugin.psd1` registers the public module. `Installer.MicaSetup.psd1` registers its native family entry points. The configuration model is classified in the managed reader without a separate format catalog.

### Implementation map

- `Modules/Dumplings.Plugins/Plugins/Installer.MicaSetup/Source/Managed/MicaSetup/MicaSetupReader.cs`: PE, CLR metadata, CIL, and ResourceManager reader.
- `Modules/Dumplings.Plugins/Plugins/Installer.MicaSetup/Libraries/Installers/MicaSetup.psm1`: format semantics, result composition, payload analysis, and extraction.
- `Modules/Dumplings.Plugins/Plugins/WinGet.Analysis/Libraries/Infrastructure/InstallerAnalyzer.psm1`: provider-neutral family detection and parser orchestration.
- `Modules/Dumplings.Plugins/Plugins/WinGet.Analysis/Libraries/WinGet/WinGetAnalysis.psm1`: WinGet suggestion projection.

## Representative fixtures

- Official v1.0 demo installer: Costura Pack references, UsePack configuration, and unconditional elevated route.
- Official v1.1 demo installer: first Option model, the transitional `MicaSetup.Core.Option` plus `UsePack` host route, and the historical `IsCrateAsAutoRun` spelling.
- Official v1.3 demo installer: legacy Option schema and unconditional elevated route.
- Official v2.0 demo installer: early v2 release with the legacy source-compatible Option schema.
- Official v2.5 demo installer: modern Option schema, request-execution-level attribute, WPF resource streams, and payload sidecars.
- Official v2.5.6 installer: modern Option schema with collection-expression output, overlay-pattern array support, and four compiled language dictionaries.
- Focused tests check a truncated managed resource range, a corrupt `publish.7z` body that still passes structural detection, unresolved CLR expressions, and collision rename behavior.

### Coverage

#### Supported capabilities

| Capability | Pack | OptionLegacy | OptionModern |
| --- | --- | --- | --- |
| Structural detection | Yes | Yes | Yes |
| Exact builder patch version | Usually unavailable | Usually unavailable | Usually unavailable |
| Generated scalar options | Yes for supported CIL | Yes for supported CIL | Yes for supported CIL |
| Literal arrays and official close objects | Limited by schema | Yes where emitted | Yes |
| Payload catalog and extraction | Yes | Yes | Yes |
| Constant encrypted payload | Shared SharpCompress route, no per-model fixture asserted | Shared route | Shared route |
| Dynamic payload password | Unresolved | Unresolved | Unresolved |
| Payload architecture and dependencies | Selective bounded analysis | Yes | Yes |
| Scope | machine from unconditional elevation | resolved host evidence | resolved host evidence |
| Built-in ARP | machine route | machine route | machine route |
| User-mode uninstall data | N/A in verified v1 | `Uninst.dat` | `Uninst.dat` |
| Hidden ARP | where configured | where configured | where configured |
| Built-in shortcuts and system effects | source-backed options | source-backed options | source-backed options |
| Literal static registry associations | where present | where present | where present |
| Arbitrary custom C# | reported (never executed) | reported (never executed) | reported (never executed) |
| Proven silent installation | No | No | No |

"Yes" describes a reader capability, subject to the compiled options and archive support. The fixtures below identify the models exercised; they do not cover every combination in the table.

#### Persistent real fixtures

| Fixture | Route | Regression purpose |
| --- | --- | --- |
| Official v1.0.0 installer | `Pack` | Costura Pack references, `UsePack`, and unconditional elevated route |
| Official v1.1.0 installer | `OptionLegacy` | transitional `MicaSetup.Core.Option` plus `UsePack` and the historical autorun spelling |
| Official v1.3.0 installer | `OptionLegacy` | later v1 option schema and elevation behavior |
| Official v2.0.0 installer | `OptionLegacy` | v2 source reorganization on the same physical format |
| Official v2.5.4 installer | `OptionModern` | request-execution-level, WPF streams, path options, and payload sidecars |
| Official v2.5.6 installer | `OptionModern` | collection-expression arrays, overlay patterns, and multilingual resources |

`Modules/Dumplings.Plugins/Tests/Installers/MicaSetup.Tests.ps1` checks the three model labels, stream position, non-executable PE rejection, truncated resources, bounded symbolic values, hidden-ARP and user `Uninst.dat` projection, and selected, raw, and full extraction. The family suite does not establish a per-model encrypted or wrong-password fixture matrix.

#### Known gaps

| Gap | Current handling | Evidence needed to close it |
| --- | --- | --- |
| Arbitrary custom C# | report unresolved compiled behavior | inspect available package source or validate effects in a VM |
| Dynamically computed option values | retain expression and source offset | add a bounded evaluator only for a pure, source-backed operation with fixtures |
| `RegistryKey` object flows | do not project partial writes | implement root, view, key lifetime, call, and condition state when a real package requires it |
| Custom overlay handler | report handler presence and literal rules | inspect handler source or compare post-install files |
| Unsupported close-application construction | preserve count or unresolved object evidence | isolate the constructor or method pattern with source and generated media |
| Silent installation | return interactive-only evidence | prove a fork-specific handler and validate unattended behavior |
| Exact builder patch version | report configuration compatibility | explicit structured runtime identity independent of replaced assembly identity |
| First-run application effects | outside setup projection | compare after-install and after-first-run snapshots |

These limits are trust-boundary choices. General managed-code execution would turn static analysis into running an untrusted installer.

#### False-positive controls

The tests reject ordinary WPF applications, marker-only managed executables, standalone 7z archives, MicaSetup strings without a valid ResourceManager stream, and Kachina installers. Future detection changes must retain the configuration-host and exact payload-resource requirements.

#### Validation expectations

A CIL evaluator change needs a generated method fixture and a distinct official artifact using the same lowering. A resource-reader change needs malformed-table tests and v1/v2 real media. ARP, scope, ACL, certificate, custom code, and first-run behavior require VM evidence when they affect manifest matching or deployment safety.
