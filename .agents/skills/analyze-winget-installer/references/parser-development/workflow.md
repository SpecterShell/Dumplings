# Parser development workflow

## Boundaries

Keep reusable binary, compression, archive, PE, and safe-path mechanics in shared infrastructure. Keep format semantics and licensed assets in the family that owns them. For an opt-in GPL parser family under `Presets/gpl-parsers.yaml`, verify the plugin against the same fixtures before changing the implementation or adapter.

Read [Binary notation](binary-notation.md), [parser contracts](contracts.md), and [performance](performance.md) before changing a parser.

For optimization work, use the [measurement procedure](performance-measurement.md) to separate startup, parsing, allocation, and retained memory. The [measured results](performance-results.md) explain which changes improved time, allocation, or resident memory and where they did not.

## Loading

Declare shared infrastructure as plugin dependencies so it loads before format modules. Guard managed source compilation so repeated imports and parallel runspaces do not define the same type twice. Use `Installer.Toolkit` for shared production mechanics.

Edit production families under `Modules/Dumplings.Plugins/Plugins/Installer.<family>`. Each family owns its parser and notices. The Toolkit owns the shared bootstrapper helper, `installer.pipeline`, and registry. Follow [Load Dumplings plugins](../../../use-dumplings-functions/references/plugin-loading.md) for a selected checkout or standalone export. Paths such as `Libraries/Installers/Burn.psm1` inside an owner descriptor are relative to that owner.

Select GPL families explicitly. Put new parser and facade tests with their implementation. Run the focused tests in fresh PowerShell 7.4 and 7.6 sessions when changing a managed reader or its loading contract. Keep links to [retained tests and fixtures](https://github.com/SpecterShell/Dumplings.Plugins/tree/7cbbed5634fbd66ee61e19478b4c9da020f50731/Legacy/InstallerParsers/Tests) when they document the original evidence.

## Internal modules and shared helpers

Split a family only along substantial, independently testable responsibilities such as container decoding, project interpretation, or payload extraction. Import implementation `.psm1` modules locally with explicit exports. Keep public commands in the original family module. Pass operation contexts as parameters and keep descriptor initialization in the owning layer. Do not copy another module's mutable script variables, introduce global private commands, or add generated proxy functions. Tests for private state and mocks must target the implementation module that now owns the code.

Before adding a family-prefixed helper, check the existing binary, archive, runtime, Text, and Object modules. Shared readers must preserve the caller's encoding policy, offset base, enclosing-record limits, stream position, and ownership. Similar-looking helpers with different recovery or format rules should remain separate. Record public-command metadata, fixture outputs, extraction hashes, and benchmark results before a structural refactor. When comparing them afterward, normalize only known temporary paths.

## External tools

Parser modules, tests, bridges, and CI must not depend on `7z.exe`, NanaZip, `isx.exe`, vendor builders, Python extractors, or other executable parsers. Agents may use them for research, with findings corroborated by format sources or independent evidence.

## Catalog-driven versioned formats

Store source-backed layout differences in a data catalog. Each descriptor names the loader, framing, record, payload, checksum, and transform routes and builds field schemas from ordered deltas. When a parse uses one layout, select the catalog row before expanding its field schemas. Cache that descriptor on first use and give each parse a private copy if validation can change its state. Test that every row resolves, including formats absent from current fixtures.

Dispatch handlers by descriptor ID. Version numbers may select descriptors, while record readers obtain offsets from those descriptors. Byte-equivalent rows proven by source may share a route while retaining all aliases. Validate full record consumption when signatures cover different structures. A future-version fallback may use only the nearest older descriptor with the same edition, character mode, and loader family. It must pass every count, offset, checksum, record-boundary, and stream-boundary check.

Vendor builders can establish historical layouts, but they run only in a checkpointed VM. Download pinned official builders into the sibling `Dumplings-TestFixtures` cache, copy them into the VM, compile deterministic samples there, and copy only the generated fixtures and expected hashes back. Record the compiler version and the emitted internal structure version separately. Tests may use archived builder installers as real-layout fixtures without executing them. Keep these cases optional when no durable official URL exists.

When extending support, list the published releases between the last verified builder and the new endpoint, including parallel stable branches where applicable. Pin and probe available media, inspect the actual layout and compare an extracted payload hash for each release tested. Record missing binaries, source-only tags and untested build options separately. A passing endpoint does not prove the intervening layouts: the Inno 7.1.0 and 7.1.1 self-installers use different setup-data signatures.

## Adding a parser

1. Capture stable fixtures and source-backed format references.
2. Define strict content-based detection with false-positive rejection.
3. Parse one opened installer through bounded ranges and preserve stream ownership.
4. Return the shared result contract plus family-specific evidence.
5. Add a focused family workflow and internals page.
6. Add generated malformed fixtures and at least three meaningfully different real layouts when format behavior varies.
7. Cover both the preset-backed facade and the family operation when their shared contract changes.
8. Run targeted Pester suites, ScriptAnalyzer, parity checks, and `git diff --check`.

Extractors resolve paths before managed calls, extract all files when `-Name` is omitted, and expose a collision policy. Interactive calls prompt only after a collision is found. Parser-to-parser calls select a noninteractive policy explicitly.

## Documentation structure

Prefer a few cohesive references per family. Keep architecture and history together, runtime and ARP together, and implementation and coverage together unless those topics are substantial enough to need separate pages. Update inbound links and anchors in the same change as a merge.

Write family workflow headings in sentence case and keep this core order:

1. `When to use`
2. `Detection`
3. `Static analysis`
4. `Manifest shape`
5. `WinGet defaults and overrides`
6. `Apps & Features`
7. `Scope and architecture`
8. `VM validation`
9. `Known examples`

Add `Wrapper behavior`, `Update feeds`, `Dependencies`, or `Silent behavior` only for family-specific guidance. Put parser commands under `Static analysis` and link to the matching internals overview near the first command. Keep shared manifest, wrapper, evidence, and VM procedures in their canonical workflows.

Use this order for parser-internals overviews:

1. `Supported formats and variants`
2. `Binary structure`
3. `Detection invariants`
4. `Metadata projection`
5. `Bounds and malformed input`
6. `Performance considerations`
7. `Known gaps`
8. `Implementation mapping`
9. `Representative fixtures`
10. `Source references`

Put family-specific subjects beneath these headings. An expanded family's overview summarizes the supported routes and links directly to the owning technical section. Do not repeat field tables, runtime rules, or full fixture evidence there. Compact families can keep their complete reference in the overview.

Detailed pages use `Binary structure`, `Parsing behavior`, `Metadata projection`, and `Limits and gaps` in that order, omitting sections that do not apply. Optional `Performance considerations`, `Implementation mapping`, and `Representative fixtures` follow in that order. Use third-level headings for named formats, records, algorithms, or runtime phases, and lower levels for their parts. Do not repeat a subject heading among siblings.

Every detailed page links back to its family overview. Keep upstream references once under `Source references` at the end of that overview. Preserve source qualifiers, builder versus structure versions, and licensed attribution when relocating a section. When replacing duplicated text with a link, retain any evidence present in only one version and check conflicting claims against the current reader or cited source.

Review workflows near 250 lines or 2,500 words and internals near 300 lines or 3,000 words. Remove duplication before splitting. Keep small families in one overview and use separate pages only for substantial subjects. Keep the complete core outline in the main workflow, with direct section links to detailed material. Use descriptive headings without numbering steps across files.
