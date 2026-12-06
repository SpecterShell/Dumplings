# Notes for implementing an Inno format reader

See the [family overview](overview.md) for supported formats and source references.

Read the other pages in this directory first. They describe the producer and runtime that a reader is trying to reconstruct. This page records the small set of implementation consequences specific to Dumplings.

## Parsing behavior

### Route selection

The reader uses the setup-data identity as a catalog key. One descriptor selects:

```text
edition and character mode
+-- loader route
+-- metadata framing route
+-- complete setup-header schema
+-- count schema and record schemas
+-- file-location schema and digest
+-- payload framing and compression capabilities
`-- executable call-transform route
```

The catalog covers the layouts recorded by innounp from 1.3.21 through 6.7 and the official `7.0.0.3`, `7.1.1`, and `7.2.0` structures. The corresponding recent descriptor IDs are `700003-u`, `710100-u`, and `720000-u`. Header field indexes belong to the selected schema, including ARP directives and architecture expressions. My Inno Setup Extensions and ResTools have explicit routes. ISX remains identifiable but unsupported without a complete structure specification. `Get-InnoFormatInfo` uses loader, signature, and edition evidence without reading the full setup records. A `NearestOlderPendingValidation` result is only a layout candidate and does not prove that the full records or payload can be read.

In the tagged 7.2 preview source, `Shared.Struct.pas` removes the `poweruser` member of the packed privilege enum. Ordinals 1 and 2 now mean `admin` and `lowest`; in 7.1.1 they mean `poweruser` and `admin`. The rest of the record layout still uses the 7.1.1 schemas. The 7.2 compression enum adds Zstandard at ordinal 5. Zstandard wraps file payload chunks directly after the Inno chunk marker. Metadata blocks still use the existing LZMA framing.

### Runtime projection

Built-in ARP evidence is reconstructed from Inno's rules without string probing:

- normalize expanded `AppId` and append `_is1` only for the built-in key;
- select HKLM/HKCU and registry view from proven install mode;
- retain separate conditional results for user and machine routes;
- expand known constants symbolically where final target state is not available;
- leave code, registry, environment, and external-call values unresolved;
- keep custom `[Registry]` ARP writes separate from the built-in entry.

Manifest-relevant `{code:...}` constants and dynamic `CreateUninstallRegKey` or `Uninstallable` checks trigger Pascal Script analysis on demand. The static evaluator follows direct jumps and resolved comparisons. An unresolved `JumpZ`, `JumpNZ`, or `JumpF` forks isolated constant environments, with at most 16 paths and eight branch levels. Arithmetic and comparison results remain local to each path. A result is accepted only when every path terminates within its instruction budget and agrees on value and type-compatible semantics.

Directive checks use Inno's `not`, `and`, and `or` expression spelling. Proven Boolean function returns can resolve those expressions. A host call such as `IsParamSpecified`, registry inspection, or environment inspection remains unknown, even when the surrounding expression is simple. This distinction is why a portable-mode installer can retain a dynamic ARP warning while a branch-heavy constant helper resolves successfully.

Likewise, an architecture expression describes admission and install mode. It does not make the outer SetupLdr PE architecture the package architecture.

The pre-install compatibility check reuses the bounded IFPS evaluator in an x86 execution context. It follows the program entry point, `InitializeSetup`, `InitializeWizard`, and `PrepareToInstall`, propagates primitive call arguments through direct helpers, models the IFPS argument/result stack and simple `SetPtr` aliases, and resolves `IsWin64` and `Is64BitInstallMode` as false. `PrepareToInstall` receives the runtime's initial `NeedsRestart = False`. An `Out` argument invalidates the pointed-to value, including a function's return variable, so stale constants cannot suppress a later registry fallback. Registry functions validate the explicit root flags without touching the host registry; other registry results stay unknown. Only a 64-bit-view exception proven on every reachable pre-install path excludes x86. An earlier callback that may cancel, an opaque host call, exception flow, recursion limits, or the shared 16,384-instruction budget prevents promotion to a mandatory requirement. The evaluator can continue after an opaque call to collect conditional hazards, but that path cannot establish successful completion or a mandatory failure. Registry-free scripts retain the header-only fast path; detailed analysis reuses its already decoded program.

### Extraction and passwords

Fully encrypted metadata is unsupported. When the metadata is readable but the payload has file encryption, inspection can report the encryption state and extraction rejects it. The extractor has no password or decryption route.

External disk slices are supported when the required media files are available. The extractor reads `SlicesPerDisk`, reproduces the official numbered or letter-suffixed filename mapping, validates every `idska32`/`idskb32` header and declared file size, and presents only the catalogued compressed ranges as one bounded stream. Missing slices remain a deterministic missing-media error. Their bytes cannot be synthesized.

Use `Expand-InnoInstaller -DiskSourcePath <path[]>` when slices are stored outside the setup executable directory. Each path can name a search directory or an explicit slice file. The default search includes the setup executable directory. The parser opens only the current slice and never concatenates complete media in memory.

`Expand-InnoInstaller` returns `FileInfo` objects for files written. Without `DestinationPath`, it writes next to the installer. The default cumulative output budget is 16 GiB, adjustable via `MaximumExpandedBytes`. The end of an individual file's decoded chunk range, including its solid prefix, cannot exceed 1 GiB. The first output for a physical location is published after digest verification and can be reused for aliases.

### Static and dynamic behavior

Inno Setup mixes several kinds of behavior:

```text
Compile-time
+-- preprocessor expansion
+-- script parsing and validation
+-- wildcard/source-file enumeration
`-- Pascal Script compilation

Initialization time
+-- command-line and INF loading
+-- setup-data decoding
+-- language and architecture selection
+-- constants and previous-install data
+-- privilege selection and possible elevated respawn
`-- InitializeSetup / InitializeWizard code events

Selection and install time
+-- type, component, and task selection
+-- version/language/component/task/Check filters
+-- BeforeInstall and AfterInstall callbacks
+-- file, registry, icon, INI, delete, and run actions
`-- uninstall-log recording and rollback

First application run
`-- outside Inno Setup; may add associations or other state
```

A learner should identify the phase that owns an observed value. A literal registry record is available statically. `{code:...}` is not. A registration performed by the installed application is not part of the installer format at all.

## Limits and gaps

### Static-analysis boundary

The GPL implementation is split into locally imported layers: `InnoFormat.psm1` owns loader/header/catalog decoding and per-operation analysis contexts; `InnoScript.psm1` owns bounded Pascal Script analysis; `InnoPayload.psm1` owns slice streams, payload decompression, and CALL transforms. `Inno.psm1` retains public APIs and result composition. The resolved format catalog is initialized only in the format layer, and callers receive copied selected layouts through the analysis context.

A format reader can establish:

- the exact setup-data identity, edition, character mode, and container route;
- literal setup directives and declarative entry records;
- architecture admission and 64-bit-mode expressions;
- literal scope configuration and override capability;
- built-in ARP identity and values when their expressions can be resolved;
- file, registry, icon, INI, delete, and run records;
- payload locations, compression, integrity, and extracted files;
- names of Pascal Script callbacks, typed IFPS structure, direct calls, immediate constants, and conservative runtime-effect categories.

It cannot treat target-machine registry or environment state, external DLL calls, child installers, or first-run application behavior as resolved literals. A `{code:...}` value may be projected when every terminal path in its bounded function analysis returns the same primitive constant. Calls, indirect state, exception flow, unsupported opcodes, divergent returns, and truncated paths keep the value unresolved.

### Required validation

Before exposing metadata, validate:

- PE/resource or legacy loader identity and table checksum;
- absolute offsets, sizes, and non-overflowing ranges;
- exact 64-byte setup identity;
- encryption-header and compressed-block integrity;
- bounded record counts and lengths;
- full record consumption under the selected schema;
- chunk and decompressed-output limits;
- file-location ranges and digest kind;
- destination paths before extraction;
- solid-stream reuse without unbounded materialization.

Unknown fields remain unknown. Do not infer a field from a nearby readable string after structural parsing fails.

## Performance considerations

### One analysis context

Inspection builds one analysis context for the loader, catalog choice, and parsed header. This avoids parsing the same metadata for each projected field, but helpers can open their own bounded read streams. A reusable analysis context can carry:

```text
resolved path and PE layout
loader offset table
format descriptor
decoded setup header and entry arrays
file-location catalog
payload stream index
symbolic runtime state
```

Extraction reads bounded ranges for selected locations and caches location records. Several names for the same location reuse the first verified output. Distinct locations in one solid chunk are decoded separately, so a large prefix can be traversed more than once. A single forward pass over all selected files would be a separate optimization.

In a prior local profile, file-table discovery dominated warm inspection on Qoder 1.14.1. The path check rejects control characters and U+FFFD with a compiled regex. In three alternating pairs of fresh PowerShell processes, with one warm-up and two timed inspections per process, median Qoder 1.14.1 inspection fell from 2.68 s and 666 MiB allocated to 2.18 s and 540 MiB. Peak working set remained about 334 MiB. The official 7.1.1 builder stayed near 0.28 s, and NetWorx 26.10 near 0.15 s. Full metadata JSON matched on all three inputs with the path change tested by itself. These are historical comparisons and do not measure end-to-end preset dispatch.

In a separate run of the same shape, median preview inspection fell from 713 ms and 95 MiB allocated to 399 ms and 52 MiB. That comparison includes the exact 7.2 route, which avoids validating the table under the older-layout fallback and then traversing it again. The privilege value intentionally differs from baseline.

## Implementation mapping

### Implementation locations

- GPL format implementation: `Inno.psm1`, `InnoFormat.psm1`, `InnoPayload.psm1`, and `InnoScript.psm1` under `Modules/Dumplings.Plugins/Plugins/Installer.Inno/Libraries/Installers`
- declarative layouts: `Modules/Dumplings.Plugins/Plugins/Installer.Inno/Libraries/Installers/InnoFormatCatalog.psd1`
- managed slice and executable transform readers: `InnoSliceStream.cs` and `InnoCallTransform.cs` under `Modules/Dumplings.Plugins/Plugins/Installer.Inno/Source/Managed/Inno`
- IFPSLib maintenance: [rebuild utility](../../../../../../Modules/Dumplings.Plugins/Plugins/Installer.Inno/Utilities/Update-IFPSLibAssets.ps1) and [asset pins](../../../../../../Modules/Dumplings.Plugins/Plugins/Installer.Inno/Assets/IFPSLibAssets.psd1)
- Public facade: `Modules/Dumplings.Plugins/Plugins/Installer.Inno/Libraries/Installers/Inno.psm1`
- focused package workflow: [Inno Setup workflow](../../families/inno/workflow.md)
- general parser rules: [Parser development](../../parser-development/workflow.md)

Select `Installer.Inno` in `Preset.yaml` for both the public helpers and the `inno` pipeline registration. The descriptor dispatches `FormatInfo`, `Inspect`, `Script`, and `Expand` through private runspaces in the host process. Registry extraction defaults to `Rename` and rejects `Prompt`. Public extraction can prompt on collisions through the caller's host.

## Representative fixtures

### Regression evidence

Tests should cross format transitions and avoid collecting many installers that share the same route. Useful boundaries include:

- fixed legacy loader versus resource table v1 and v2;
- legacy zlib, chunked32, and chunked64 metadata;
- ANSI and Unicode records;
- Adler32, CRC32, MD5, SHA-1, and SHA-256 file locations;
- each compression and executable-transform generation;
- official, My Inno Setup Extensions, and ResTools editions;
- `UseSetupLdr=no`, embedded payload, and disk-spanned layouts;
- literal, built-in-constant, registry/environment-constant, and code-constant values.

Generated malformed fixtures should target range overflow, excessive counts, truncated records, invalid checksums, expansion cycles, and decompression limits. Historical real fixtures should come from official archived builders or durable vendor installers and live in the shared fixture cache.

`Tests/Inno/Inno.CurrentBuilders.Tests.ps1` in the plugin store pins the official 6.7.1, 6.7.2, 6.7.3, 6.7.4, 7.1.0 x64, 7.1.1 x64, and 7.2.0-preview-1 x64 installers and the extracted `ISCC.exe` hashes. The 6.7.x cases use `6.7.0`, 7.1.0 uses `7.0.0.3`, and the preview uses `7.2.0` as their setup-data signatures. Tests read these executables as data. The official preview installer uses LZMA2 for its payload even though its descriptor advertises Zstandard. A synthetic Zstandard chunk covers truncation and digest mismatch.

`Inno.CompilerZstd.Tests.ps1` reads a separate x64 installer built with the pinned official 7.2.0-preview-1 compiler in Windows Sandbox. It verifies the recorded Zstandard method and frame magic, extracts two files at different offsets within one solid chunk, and checks that damage to the frame magic prevents the selected file from being published. This verifies embedded solid Zstandard extraction. It does not cover Zstandard across external disk slices or encrypted payloads.
