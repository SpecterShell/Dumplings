# Generic EXE fallback parser internals

This reference supports parser implementation and review. For installer analysis and manifest authoring, use the [Generic EXE fallback workflow](../../families/generic-exe/workflow.md).

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

Generic EXE is the analyzer's unresolved PE route; it has no family plugin or supported variants of its own. Registered family probes and parsers run first. Failure to confirm one does not establish that the application is portable.

## Binary structure

Because Generic EXE is a fallback classification without a canonical file format, it has no fixed binary layout. Record only structures independently proven by the analyzer, such as a valid PE header, resource tree, certificate range, overlay, or embedded standard archive. Do not combine unrelated markers into an invented proprietary header.

```text
PE image (known)
+-- DOS/PE/section headers
+-- resources and certificate table (if present)
`-- overlay or nested ranges (format unknown until separately validated)
```

## Detection invariants

`Get-InstallerFileTypeEvidence` identifies PE candidates from `MZ` and raises confidence when bounded PE parsing succeeds. `Get-InstallerGenericExeFamilyCandidate` supplies string-based hints, while `Get-InstallerStructuralExeFamilyCandidate` supplies structural candidates. Successful family parsing resolves those candidates; raw strings alone stay routing hints or rejected candidates.

## Metadata projection

`Get-WinGetInstallerAnalysis` separates `DetectedFamilies`, `RoutingHints`, `RejectedCandidates`, and detector envelopes under `ParserResults`. A detector envelope carries `Name`, `Success`, `Result`, and `Diagnostics`. A failed detector's null result is not empty metadata from a confirmed installer family.

When no EXE parser succeeds, the analyzer attempts `PortableEvidence`: PE/CLR architecture, runtime dependencies, apphost or bundle evidence, and optional Tauri resources. It does not manufacture a generic ProductCode, uninstall registration, or silent command line.

## Bounds and malformed input

Header classification, bounded string windows, structural probes, and family readers have separate budgets. The analyzer catches detector failures into diagnostics and closes archive contexts after candidate processing. A classification hint cannot bypass a selected parser's offset, codec, or output checks.

## Performance considerations

The analyzer reuses candidate contexts where a family supplies one, but also performs separate header, string-window, and parser operations. Do not assume one generic analysis opens or scans the file only once. Optional embedded-MSI extraction and portable dependency inspection can add substantial work.

## Known gaps

No static fallback proves an unknown GUI executable is a custom installer or a portable application. Follow the family workflow's VM inspection procedure. A captured HTML response is classified as `HTMLDocument`, while unknown binary signatures remain `Unknown`; neither is generic EXE installer evidence.

## Implementation mapping

- Modules/Dumplings.Plugins/Plugins/WinGet.Analysis/Libraries/Infrastructure/InstallerAnalyzer.psm1

## Representative fixtures

`Tests/WinGet/WinGetInstallerAnalyzer.Tests.ps1` checks classification and analyzer results. Portable evidence has separate regressions in `Tests/Installers/Portable.Tests.ps1`, alongside focused family probe tests.

## Source references

- [Detect It Easy](https://github.com/horsicq/Detect-It-Easy)
- [Universal Extractor 2](https://github.com/Bioruebe/UniExtract2)
- [Current analyzer and result composition](../../../../../../Modules/Dumplings.Plugins/Plugins/WinGet.Analysis/Libraries/Infrastructure/InstallerAnalyzer.psm1)
