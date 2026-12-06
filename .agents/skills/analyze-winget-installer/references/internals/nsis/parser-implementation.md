# Notes for implementing an NSIS format reader

See the [family overview](overview.md) for supported formats and source references.

This page maps NSIS internals to a safe static reader. It is intentionally shorter than the format and runtime pages: the parser should reproduce only the runtime behavior needed to identify structures, payloads, and deterministic system effects.

## Binary structure

### Payload extraction

Resolve payload destinations by simulating output-directory and extraction commands. Several commands can reference one data record, so extraction needs a canonical output plus bounded aliases.

Non-solid records may be decoded independently. Solid streams require one ordered decompression pass. Compact NSISBI 3.12 can place an MTW stream around the complete solid stream or inside each compressed non-solid record. Its LZ4 codec has nested `uint16` record framing and a rolling inner-block dictionary. Every output path must pass traversal checks and collision policy before data is written. Caller-provided streams remain caller-owned, and bounded substreams must not expose the remainder of the installer.

An external NSISBI sidecar is part of the package. Legacy builders commonly use `<installer>.nsisbin`; NSISBI 3.12 uses ordered `setupN.bin` segments and stores their count and nominal split size in the extended first header. Treat these as one bounded seekable stream without concatenating them in memory. `ExtractFile` reads the external stream while `ExtractStubFile` reads embedded stub data. Select the checksum route from the ABI: legacy 3.03 verifies extracted bytes, while compact 3.12 verifies the serialized record body plus its packed-size field. Delete a partial or mismatched output.

## Parsing behavior

### Route selection

Detection should proceed from outer structure to semantic profile:

```text
PE and aligned archive start
`-- first-header route
    +-- standard 28-byte first header
    `-- NSISBI 36-byte first header
        +-- legacy high-bit flag route and optional <installer>.nsisbin
        `-- compact 3.12 flags and optional setupN.bin segment stream
        `-- logical-header compression route
            `-- block-offset width
                `-- string-control family
                    `-- command width and opcode profile
                        `-- variable layout
                            `-- payload and checksum route
```

Each route is independent. A Unicode string block does not prove official NSIS 3, and an NSISBI first header does not prove that every advertised MTW codec is available. Candidate selection should score the complete command table against source-defined opcode and arity rules. When candidates remain tied, compare the canonical meaning each route assigns to every raw opcode the installer actually uses. Equivalent mappings can proceed with generation ambiguity recorded; different mappings must stop simulation. This catches known-profile ambiguity without pretending that an arbitrary equal-arity source reorder can be inferred.

Operand validation includes command-specific invariants where arity alone is insufficient. For example, Park3 normally uses the log-enabled layout, and an all-zero record cannot be `FindProc`; that rule distinguishes its `LockWindow` records from the otherwise plausible non-log interpretation.

`EW_FPUTWS` and `EW_FGETWS` also have overlapping operand counts. The compiler stores a literal `0` or `1` in `EW_FPUTWS.offsets[2]` to select text or `FileWriteWord`, while `EW_FGETWS.offsets[2]` is a string-table offset for the maximum read length. An inserted `EW_LOG` shifts raw opcode 69 between these meanings. A value greater than one rejects the write interpretation without guessing whether logging was enabled; a value of zero or one alone cannot settle the ambiguity. Varin 0.9.32 ARM64 exercises this distinction. These checks follow `Source/script.cpp` command emission and `Source/exehead/exec.c` operand use.

Packed and solid header routes must also compete structurally. A solid LZMA property prefix can look like a packed-size word with its compression bit set. Accept a candidate only after it expands to the declared header length and its block descriptors consume valid ranges.

The selected profile should expose an edition and ABI range. It should not guess an exact compiler version that the output does not encode.

### Opcode normalization

Keep three command identities when diagnosing a stream:

| Identity | Purpose |
| --- | --- |
| Raw opcode | Integer stored in the command record. |
| Layout opcode | Value after record-width or fork-specific field handling. |
| Canonical opcode | Official semantic command after Park, log-enabled, or NSISBI normalization. |

The emulator should consume canonical opcodes only. Retaining the other values allows a malformed candidate or future catalog route to be explained without re-reading the file.

### String evaluation

String resolution is an interpreter of its own. It must process literal spans, escaped controls, variable references, shell constants, and language references with the profile's character width and control codes.

Use separate concrete and symbolic forms:

- concrete resolution supplies a chosen architecture, scope, language, and virtual state;
- symbolic resolution preserves alternatives or unresolved expressions without importing values from the host machine.

Both forms need recursion and cycle bounds. ANSI text requires the code-page semantics of the compiled runtime; decoding it with the analysis process's default encoding is not a reliable substitute for non-ASCII installers.

### Virtual runtime state

The emulator needs one mutable state for variables, stack, error and reboot flags, shell context, registry view, output directory, virtual files, virtual registry values, virtual INI files, sections, and collected effects. INI and registry reads observe only writes made earlier in that state. They never query the parser host. Shortcut creation records its path, target, arguments, icon, show command, hotkey, comment, and working-directory behavior without creating a real shell link.

Branch predicates should use three-valued results where evidence is incomplete:

```text
true     follow the true edge
false    follow the false edge
unknown  preserve alternatives within the branch and step bounds
```

Treating an unsupported opcode or target-machine read as a successful no-op can make later writes appear unconditional. The safer behavior is to mark affected state unknown, retain already proved effects, and warn about the incomplete path.

The bounded executor forks explicit alternatives for unresolved file, execution flag, string, and integer predicates. Each path owns its variables, stack, registry, INI data, virtual filesystem, handles, sections, and effect logs. It allows at most 16 paths and eight nested forks, with an aggregate step budget. At completion, recursive dictionaries and scalar values are retained only when all paths agree. Divergent variables and flags become unknown; path-specific effects retain their predicate provenance. A present or absent `IfFileExists` premise is written into that path's virtual filesystem so repeated checks do not fork again.

Host process environment variables, registry values, files, privileges, and OS properties must not leak into simulation. They describe the parser host and never the target selected by the caller.

## Metadata projection

Project Apps & Features evidence from explicit uninstall registry writes. Group writes by root, view, and key, then apply `SystemComponent` visibility and language alternatives. Architecture and scope parameters select a supported compiled branch. They must not merely filter the final result after simulation.

Keep these evidence classes separate:

- visible outer NSIS ARP entries;
- hidden outer entries;
- nested payload execution and possible delegated ARP ownership;
- portable-launcher behavior with no installation effects;
- literal protocol and file-extension association writes;
- INI writes and decoded shortcut records that can corroborate installed state;
- unresolved plug-in, child, or application effects.

PE version resources are useful corroboration but do not establish an uninstall key.

### Static and dynamic evidence

The archive proves command operands, literal strings, language alternatives, payload records, and explicit registry writes. It does not prove the result of an arbitrary native plug-in, a target-machine registry query, a downloaded child installer, or application first-run behavior.

Static analysis should preserve that boundary. For example, a literal `WriteRegStr` to an uninstall key is direct ARP evidence. A path assembled from an opaque plug-in return value is conditional evidence. A registry key created by the installed application does not belong to the NSIS runtime at all.

## Limits and gaps

### Static-analysis boundary

A static reader can prove:

- archive and logical-block structure;
- catalog-selected string, variable, command, and payload routes;
- literal and symbolically resolvable command operands;
- reachable core commands within the supported virtual state;
- direct registry, file, association, extraction, and child-process evidence;
- language, architecture, and scope alternatives represented in compiled code.

It cannot generally prove the result of a native plug-in, a target-machine query, a download, a child process, application first run, or arbitrary native code added to a custom stub. Those effects must stay conditional, unresolved, or delegated.

### Required validation

Before metadata projection, validate:

- an appropriate PE stub close to the aligned first header;
- first-header signature, flags, header length, archive length, and file bounds;
- compressed and expanded header limits;
- common-header size and every block offset/count pair;
- standard versus extended command width;
- string termination and control operands;
- language-table ranges and language-string indexes;
- command IDs, minimum arity, jump targets, and section/function ranges;
- payload offsets, packed lengths, expanded lengths, aliases, and timestamps;
- decompression completion, checksum policy, extraction paths, and total output;
- watchdog limits for recursion, steps, stack, branches, strings, and files.

Rejecting an unsupported profile is safer than interpreting a valid command as a different opcode. Opaque effects after structure has been established can produce `Incomplete`, `Ambiguous`, or `ManualValidation` diagnostics. The simulation also returns `UnresolvedFields` and branch evidence, so a successful metadata result need not describe every effect.

The reader caps the executable at 4 GiB minus one byte, the logical header at 128 MiB, and extraction at 262,144 files. The expanded output budget defaults to 1 GiB and is configurable with `MaximumExpandedBytes`. It includes aliases that share a data record and does not raise the executable, header, or file-count limits. Without a destination, the extractor creates a temporary output directory.

## Performance considerations

### One analysis context

The format layer builds a context for each inspection or extraction. Both operations use the same format routes, but separate calls do not share the parse. The context contains:

```text
NSIS analysis context
+-- resolved path and PE layout
+-- first-header/archive ranges
+-- decompressed logical header
+-- block descriptors and common-header layout
+-- strings and language tables
+-- raw and normalized command records
+-- catalog profile and candidate evidence
`-- payload data range and compression route
```

Reuse the inspection result when reading several metadata fields. Separate calls to individual readers can repeat archive and command decoding.

### Performance and failure isolation

Header discovery scans aligned candidates without loading the whole installer. Header blocks are bounded, and the managed entry batch and string reader avoid per-byte PowerShell output. Large NSISBI command tables can take a restricted metadata path after deterministic ARP recovery. That shortcut does not establish full simulation or extraction coverage.

One looping callback or unsupported section should not discard independent literal ARP evidence. Report the callback or section in `UnresolvedFields` and retain the entry range in the warning. Do not recover from malformed structural data through arbitrary string probing.

The virtual target never consults the parser host for target file state. An absent record can make `IfFileExists` fork when the supplied filesystem is incomplete, or take the missing edge when `VirtualFileSystemComplete` is set. File operations such as a failed open can still take their missing-file/error path while reporting unknown file evidence. For an existing installation, supply explicit file records with the versions, timestamps, and contents that matter.

Feature flags affect runtime semantics. In particular, `SF_SELECTED` controls execution only in a stub compiled with component-page support. Detect that feature from the page table before skipping an unselected section. `SetCurInstType` must update ordinary section flags from their install-type masks, matching `SetInstType` in `components.c`.

## Implementation mapping

### Implementation locations

| Responsibility | Location |
| --- | --- |
| Declarative ABI profiles | `Modules/Dumplings.Plugins/Plugins/Installer.NSIS/Libraries/Installers/NSISFormatCatalog.psd1` |
| Header, profile, command, compression, and extraction routes | `Modules/Dumplings.Plugins/Plugins/Installer.NSIS/Libraries/Installers/NSISFormat.psm1` |
| Strings, virtual state, command simulation, and evidence projection | `Modules/Dumplings.Plugins/Plugins/Installer.NSIS/Libraries/Installers/NSISSimulation.psm1` |
| Managed entry, string, and stream helpers | `Modules/Dumplings.Plugins/Plugins/Installer.NSIS/Source/Managed/NSIS` |
| GPL parser commands and operation composition | `Modules/Dumplings.Plugins/Plugins/Installer.NSIS/Libraries/Installers/NSIS.psm1` |
| Protocol and file-extension helpers | `Modules/Dumplings.Plugins/Plugins/Installer.NSIS/Libraries/Installers/NSISHelpers.psm1` |
| Selected family descriptor and adapter | `Modules/Dumplings.Plugins/Plugins/Installer.NSIS/Installer.NSIS.psm1` |
| Current parser regressions | `Modules/Dumplings.Plugins/Tests/NSIS` |
| Retained parser regressions | [InstallerParsers/Tests/NSIS](https://github.com/SpecterShell/Dumplings.Plugins/tree/7cbbed5634fbd66ee61e19478b4c9da020f50731/Legacy/InstallerParsers/Tests/NSIS) |
| Manifest integration | `Modules/Dumplings.Plugins/Tests/WinGet/WinGetManifest.KnownInstallers.Tests.ps1` |

Select `Installer.NSIS` in `Preset.yaml` for both the public helpers and the `nsis` pipeline registration. The selected descriptor runs the parser in a private runspace in the host process and returns objects directly. The runspace is disposed after the call and does not provide process isolation. Public extraction returns `FileInfo` objects and supports collision-only prompting. Registry `Expand` and `Invoke-NSISInstallerCommand` default to `Rename` and reject `Prompt`.

## Representative fixtures

### Regression evidence

Use synthetic fixtures for corrupt lengths, profile ambiguity, individual opcode semantics, string controls, and codec framing. Use real fixtures for compiler/fork transitions and generator behavior. A real installer proves only the route it exercises. It does not establish the entire edition.

Persistent downloads belong under the sibling `Dumplings-TestFixtures` cache. Do not depend on `Downloads`, `Temp`, `Sandbox`, or installer-submission folders.
