# Archive parser internals

This reference supports parser implementation and review. For installer analysis and manifest authoring, use the [Archive workflow](../../families/archive/workflow.md).

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

This reference covers shared archive and standard CAB mechanics (there is no `Installer.Archive` plugin). The analyzer has a top-level ZIP route and distinguishes ZIP-based MSIX by package structure. The Toolkit's archive APIs inspect additional formats through the pinned managed provider; that does not imply automatic analyzer routing for every container or codec.

## Binary structure

Archives do not share one binary layout. Identify the outer signature, parse that format's catalog, and route selected entries by content.

```text
Archive
+-- format header/signature         ZIP, 7z, RAR, TAR, or another supported type
+-- entry catalog                   names, sizes, compression, CRC/hash
`-- selected bounded entry range
    `-- PE / MSI / MSIX / font      route again by content
```

Entry offsets and lengths are container-relative. A ZIP central directory is catalog evidence; it does not prove that an entry is safe to export.

### Standard cabinets

The Toolkit reads a single cabinet's directory without decompressing folder data. Offsets are cabinet-relative and integers are unsigned little-endian. The supported header version is 1.3.

```text
CFHEADER: 36 bytes, followed by optional reserve data
  0x00  4  "MSCF"
  0x08  4  cabinet length
  0x10  4  first CFFILE offset
  0x18  2  minor=3, major=1
  0x1A  2  folder count
  0x1C  2  file count
  0x1E  2  flags: previous / next cabinet / reserve present
+-- CFFOLDER: 8 bytes + folder reserve
|     data offset:u32, block count:u16, compression:u16
+-- CFFILE: 16 bytes + NUL-terminated name
|     length:u32, folder offset:u32, folder index:u16,
|     DOS date:u16, DOS time:u16, attributes:u16
`-- CFDATA: 8 bytes + data reserve + compressed bytes
      checksum:u32, compressed length:u16, expanded length:u16
```

Stored and MSZIP folders have a portable decoder. MSZIP blocks begin with `43 4B` (`CK`), followed by raw DEFLATE. Each block expands to at most 32 KiB and may reference the previous 32 KiB within its folder. A synthetic non-final stored block supplies this history to .NET's decoder. Folder changes reset history. Nonzero CFDATA checksums cover the compressed data and the size/reserve fields. A zero checksum means none was supplied.

The reader handles reserve areas and UTF-8 names marked by attribute `0x80`. Unmarked high bytes use the active Windows ANSI code page from `GetACP`, which can differ from the runspace culture and can be UTF-8. Linux uses code page 1252 for unmarked names. Other legacy code pages remain a portability limit.

## Detection invariants

Validate entry counts, declared and expanded sizes, checksums, compression support, recursion depth, and destination paths before extraction. Reject rooted, traversing, duplicate, linked, or escaping paths. Extract only selected entries when the caller does not need the full archive.

The common archive implementation for the host and worker lives in `Modules/Dumplings.Plugins/Plugins/Installer.Toolkit/Libraries/Infrastructure/Archive.psm1`. See [Binary notation](../../parser-development/binary-notation.md) and [parser contracts](../../parser-development/contracts.md).

## Metadata projection

A catalog supplies names, sizes, and physical member evidence. Package identity and ARP come from a selected nested parser (never from the archive filename). ZIP analysis keeps its result inside the same success/error detector envelope used by other analyzer routes.

## Bounds and malformed input

Apply the shared parser bounds to every offset, size, count, decompressed range, destination path, and recursion boundary. Reject malformed input deterministically.

Cabinet extraction separately limits the catalog, selected outputs and decoded folder bytes, including unselected data needed for history. `Export-CabinetSelection -MaximumEntries` limits selected outputs, while `-MaximumCatalogEntries` independently limits the directory. It checks catalog ranges and selected file completion, rejects truncated DEFLATE input and deletes its own staging files on failure. Catalogs cap names at 4,096 bytes and total file records at 16 MiB. LZX, Quantum and linked cabinet sets retain the Windows backend. Unsupported extraction on other platforms fails explicitly. Malformed supported data never falls back. The .NET decoder does not report unused trailing bytes inside an otherwise complete DEFLATE block.

`Get-CabinetPartialInfo` reads a bounded catalog from a borrowed cabinet range. `Open-CabinetMemberStream` extracts one exact stored/MSZIP member to a seekable delete-on-close spool, restores the borrowed source position, and returns the stream at position zero. The caller must dispose it. This path has no native fallback and separately bounds selected bytes and all decoded folder bytes, including the prefix needed to reach the member.

## Performance considerations

Open the installer once, reuse parsed layout evidence, and prefer bounded streams or selected-entry extraction over whole-file materialization.

Cabinet extraction skips unrelated folders, decodes a selected folder only through the last requested range and opens member outputs as their data arrives. Compressed history still requires decoding earlier blocks in the same folder.

## Known gaps

Portable CAB extraction is limited to stored and MSZIP folders in one cabinet. Path-based Windows APIs can use an additional native backend, but the partial member-stream API cannot. Generic archive availability depends on the pinned provider's codec support. Catalog readability does not prove every member can be decoded.

## Implementation mapping

`Installer.Toolkit/Libraries/Infrastructure/Archive.psm1` owns generic range and selected-entry APIs. `Export-InstallerArchiveSelection` defaults to 65,536 selected entries and 2 GiB expanded output unless a family supplies other limits.

`Installer.Toolkit/Libraries/Infrastructure/Cabinet.psm1` owns the extraction policy. `Installer.Toolkit/Source/Managed/InstallerInfrastructure/ManagedCabinet.cs` owns the portable directory and block reader. Its stream operations restore caller position and leave the stream open. `Tests/Infrastructure/Cabinet.Managed.Tests.ps1` covers format bounds, history, cleanup and Windows decoder comparisons.

## Representative fixtures

Use generated malformed fixtures and the behaviorally distinct real installers cited by the focused tests and family workflow.

Cabinet tests include a maximum-distance MSZIP reference spanning three blocks and a Windows-generated LZX cabinet. Wrapper suites cover Burn, IExpress and dotNetInstaller.

## Source references

- [SharpCompress](https://github.com/adamhathcock/sharpcompress)
- [Microsoft Cabinet format](https://learn.microsoft.com/en-us/previous-versions/bb417343(v=msdn.10))
- [Current archive mechanics](../../../../../../Modules/Dumplings.Plugins/Plugins/Installer.Toolkit/Libraries/Infrastructure/Archive.psm1)
- [Cabinet APIs and ownership](../../../../../../Modules/Dumplings.Plugins/Plugins/Installer.Toolkit/Libraries/Infrastructure/Cabinet.psm1)
- [Managed cabinet reader](../../../../../../Modules/Dumplings.Plugins/Plugins/Installer.Toolkit/Source/Managed/InstallerInfrastructure/ManagedCabinet.cs)
