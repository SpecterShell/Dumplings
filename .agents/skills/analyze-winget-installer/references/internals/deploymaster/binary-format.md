# DeployMaster binary format

See the [family overview](overview.md) for supported formats and source references.

## Binary structure

DeployMaster keeps an absolute package locator at file offset `0x80`. The locator protects a bounded package range with expected file size and CRC32. The package begins with a version-dependent 66-, 70-, or 74-byte control prefix whose first five bytes are the shared LZMA properties, followed by runtime cores, typed metadata blocks, and file ranges.

```text
PE setup stub
+-- locator at [abs] 0x80
`-- package at PackageOffset
    +-- catalog-selected 66/70/74-byte control prefix
    |   `-- 5-byte LZMA properties at prefix offset 0
    +-- x86 and/or x64 runtime cores
    +-- language data block
    +-- identity data block
    +-- current package-settings preamble and portable-folder block
    +-- metadata-resident file payloads
    +-- component data block
    +-- CRLF file-name data block
    +-- parallel file catalog
    +-- install-tree data block
    +-- registry-operation data block
    +-- file-association data block
    +-- prerequisite, completion, uninstall, and update tail
    +-- catalogued payload ranges
    +-- optional zero padding to 8-byte alignment
    `-- optional Authenticode certificate table
```

```text
Base   Offset  Size  Field
-----  ------  ----  ---------------------------------------------
[abs]  0x80    4     PackageOffset, uint32 LE -> [abs]
[abs]  0x84    4     IntegrityLength, uint32 LE
[abs]  0x88    4     ExpectedCRC32, uint32 LE
[abs]  0x8C    8     ExpectedFileSize, uint64 LE
[abs]  0x94    4     Reserved/observed
```

The CRC covers only the declared integrity range. `ExpectedFileSize` is the logical end of the DeployMaster package. Signed media can append zero padding through the next eight-byte boundary and a PE certificate table whose offset and size must agree with the PE security directory and physical EOF. The parser requires `PackageOffset` to equal the PE overlay offset after complete package parsing. The data-driven format catalog selects `Header66` for observed 6.0.1-6.1.2 media, `Header70` for observed 6.5.1-7.1.1 media, and `Header74` for observed 7.2.0-7.7.0 media. These release ranges describe fixtures. Dispatch still depends on structural range checks. Undocumented control fields remain `Observed`, and truncated or expanding-out-of-bound ranges are rejected.

The three control-prefix layouts share one normalized field map. Let `Shift` be `-8` for `Header66`, `-4` for `Header70`, and `0` for `Header74`.

```text
Base       Offset            Size  Field
---------  ----------------  ----  -----------------------------------------------------
[package]  0x00                 5  raw-LZMA properties: property byte + dictionary size
[package]  0x05                 8  supported-Windows platform bitset, uint64 LE
[package]  0x0C                 1  bit 7 permits future Windows releases
[package]  0x0D                 4  Windows 10 min/max codes, Header70/Header74 only
[package]  0x11                 4  Windows 11 min/max codes, Header74 only
[package]  0x15 + Shift         1  scope selector
[package]  0x16 + Shift        12  x86 core offset/stored size/expanded size, uint32 LE
[package]  0x22 + Shift        12  x64 core offset/stored size/expanded size, uint32 LE
[package]  0x2E + Shift         4  language data-block absolute offset, uint32 LE
[package]  0x32 + Shift         6  compiled expiration year/month/day, uint16 LE
[package]  0x38 + Shift         4  expiration-message absolute offset, uint32 LE
[package]  0x3C + Shift         2  expiration-message UTF-16 code-unit count, uint16 LE
```

Core offset zero means absent. The x64 offset also uses `0xFFFFFFFF` in the x86-only-on-x86 route. Offset, stored size, and expanded size form one indivisible tuple. A partially zero tuple is invalid. The runtime cores use the package-level raw-LZMA properties and must expand to their exact declared sizes.

### Locator-based package

DeployMaster 6 and later keeps a fixed absolute locator in the PE stub. Integers are little-endian and offsets are absolute unless a layout says otherwise.

```text
Base   Offset  Size  Field
-----  ------  ----  -----------------------------------------------
[abs]  0x80       4  PackageOffset, uint32 -> PE overlay
[abs]  0x84       4  IntegrityLength, uint32
[abs]  0x88       4  ExpectedCRC32, uint32
[abs]  0x8C       8  ExpectedFileSize, uint64
[abs]  0x94       4  Reserved/observed
```

`PackageOffset + IntegrityLength` is the protected package-control boundary and `ExpectedCRC32` covers exactly that range. `ExpectedFileSize` is the logical package ending. Signed media may add zero alignment through the next eight-byte boundary followed by the exact PE certificate-table range; any other physical-size disagreement is invalid.

```text
PE setup stub
+-- locator at absolute 0x80
`-- package at PackageOffset
    +-- 66-, 70-, or 74-byte control header
    +-- raw-LZMA runtime core(s)
    +-- optional UTF-16LE expiration message
    +-- language data block
    +-- identity data block
    +-- Header74 package settings and optional portable-folder block
    +-- auxiliary metadata-resident payloads
    +-- component block
    +-- CRLF filename block
    +-- parallel file catalog
    +-- installation-tree block
    +-- registry block
    +-- file-association block
    +-- prerequisite, completion, uninstall, and update tail
    +-- application payload ranges
    +-- optional zero alignment
    `-- optional WIN_CERTIFICATE table
```

### Control-header profiles

All profiles start with five raw-LZMA property bytes. Let `Shift` be `-8` for Header66, `-4` for Header70, and `0` for Header74.

```text
Base       Offset            Size  Field
---------  ----------------  ----  ------------------------------------------------------
[package]  0x00                 5  raw-LZMA properties
[package]  0x05                 8  platform flags, uint64
[package]  0x0C                 1  bit 7 permits future Windows versions
[package]  0x0D                 4  Windows 10 min/max uint16 pair, Header70/74
[package]  0x11                 4  Windows 11 min/max uint16 pair, Header74
[package]  0x15 + Shift         1  scope selector
[package]  0x16 + Shift        12  x86 core offset/stored/expanded tuple
[package]  0x22 + Shift        12  x64 core offset/stored/expanded tuple
[package]  0x2E + Shift         4  language-block absolute offset
[package]  0x32 + Shift         6  expiration year/month/day, uint16 values
[package]  0x38 + Shift         4  expiration-message absolute offset
[package]  0x3C + Shift         2  expiration-message UTF-16 code-unit count
```

Core offset zero means absent. The x64 offset can be `0xFFFFFFFF` for x86-only-on-x86 media. A core tuple is indivisible: offset, stored size, and expanded size must be consistently present, bounded by the integrity region, and expand to the declared size. At least one core is required, and the language block must begin after the final core.

### Size-prefixed data block

```text
Offset  Size  Field
------  ----  --------------------------------------------------------------
+0x00      4  Size, int32
              0 = empty block
             <0 = stored bytes; byte count is -Size and data starts at +0x04
             >0 = expanded byte count; CompressedSize follows
+0x04      4  CompressedSize, int32, only when Size > 0
+0x08      n  raw-LZMA bytes using package-level properties
```

The decoder receives the next structural boundary and a maximum expanded size. A positive block must produce exactly `Size` bytes. A stored block cannot negate `Int32.MinValue`, exceed the caller limit, or consume the next record.

### File catalog

The CRLF-delimited UTF-8 filename block ends no more than a small reserved gap before the file table. The parser selects the uniquely nearest valid name block. Identity-carried readme, license, and support-DLL aliases are integrated before ordinary names; duplicate architecture-specific support-DLL names remain distinct physical entries.

Current tables serialize six parallel columns per entry: absolute offset, expanded size, stored size, OLE Automation timestamp, attributes, and CRC32. The first five values use 64 bits and CRC32 uses 32 bits, producing `44 * FileCount` bytes. Earlier locator media may keep auxiliary payloads before `PackageDataOffset`. Those offsets are reconstructed only from a unique stored-size and expanded-size record matching the table.

Equal stored and expanded sizes select direct copying. Other file entries are raw-LZMA. Extraction verifies the declared expanded size and CRC32 before preserving output.

The CRLF-delimited UTF-8 filename block ends shortly before the catalog. Observed media leaves generation- and project-dependent reserved bytes in this gap, so the file-table reader accepts a name block ending within 64 bytes of the catalog and selects the uniquely nearest valid block. The header scan itself can start up to 1 MiB before the catalog; 64 bytes is the allowed gap (distinct from the search window). Readme, license, and x86/x64 support-DLL names are omitted from this block because identity fields 7 through 10 already carry them. Readme and license aliases can identify one physical entry, but identically named x86 and x64 support DLLs remain separate catalog entries because they have separate architecture-selected payloads. Current media serializes one value per file in six parallel arrays: absolute offset, expanded size, stored size, OLE Automation timestamp, attributes, and CRC32. The first five arrays use 64-bit values and CRC32 uses 32 bits, for `44 * FileCount` bytes. Earlier media can keep one or more auxiliary payloads before `PackageDataOffset` as `[StoredSize:uint32][ExpandedSize:uint32][Data]`. The parser reconstructs each missing offset from its parallel size columns and requires a unique bounded record. A maximal strictly increasing boundary run prevents suffixes of the real offset table from being accepted as independent catalogs.

Stored size equal to expanded size selects direct copying. Other files are raw-LZMA streams using the package properties. Expansion checks the selected entry's output size and CRC32 before retaining it.

### Classic 2.5 overlay

```text
PE raw-image end
+-- BZh9...                                  BZip2 runtime member
+-- FF FF FF FF                              member boundary
+-- Length:u32 + zlib language record
+-- Length:u32 + zlib Windows-1252 identity record
+-- UI/configuration, auxiliary, and component records
+-- Length:u32 + zlib CRLF filename list
+-- parallel classic catalog columns
+-- recursive destination forests and item streams
+-- registry and file-association records
+-- unresolved prerequisite/completion records
+-- contiguous Length:u32 + zlib payload records
+-- optional zero alignment
`-- optional certificate table
```

The BZip2 boundary is accepted only when the next record begins with a valid RFC 1950 header and the member expands within 64 MiB to a valid PE. The parser walks backward from physical EOF or a validated pre-certificate ending to find a contiguous zlib payload chain, then binds the nearest safe filename record with exactly one name per ordinary payload.

Classic catalog entries contain parallel offset, observed, expanded-size, and CRC columns. Auxiliary icon, readme, license, and support-DLL records use `0xFFFFFFFF` offsets and are found by unique expanded-size and CRC pairs. Ordinary offsets must exactly match the recovered trailing record chain.

### Classic destination and behavior records

A destination forest follows each component. A byte below `0xFE` is a Windows-1252 folder-name length. `0xFE` attaches a length-prefixed zlib item stream to the current folder and closes its node list; `0xFF` closes a list without an item stream. Nested names append to the parent destination.

Flat file items use an `0x80`-family opcode and a 16-bit file index. `0x40` records describe shortcuts with a target index, three byte-length strings, flags, and a reference. `0x20` records describe URL shortcuts. Registry records begin with opcode `0x01` and a NUL-terminated `HKEY_*` root; implemented branch opcodes cover child keys, selected value names, strings, DWORD values, separators, and branch termination. Classic associations use form-feed text plus x86 icon, executable, and parameter records.

### Signed envelope

The certificate table is outside DeployMaster's logical package. Detection and expansion use the PE security directory only to validate the aligned suffix. Certificate bytes are never scanned as metadata or payload records.

### Classic 2.x route

Classic 2.x media has no `0x80` locator. Its PE overlay starts with a single BZip2 runtime member and then switches to length-prefixed zlib records.

```text
PE setup stub
`-- overlay at PE raw-image end
    +-- BZh9...                                  BZip2 runtime member
    +-- FF FF FF FF                             member boundary marker
    +-- Length:u32 LE + zlib language text
    +-- Length:u32 LE + zlib identity text
    +-- UI/configuration records, auxiliary files, and component records
    +-- Length:u32 LE + zlib CRLF filename list
    +-- classic file catalog columns
    +-- recursive component destination forests
    |   +-- NameLength:u8 + Folder:Windows-1252
    |   +-- FE + Length:u32 LE + zlib item stream
    |   `-- FF level terminators
    +-- zlib registry and file-association records
    +-- unresolved prerequisite/completion records
    +-- Length:u32 LE + zlib payload 0
    +-- ...
    +-- Length:u32 LE + zlib payload N
    +-- optional zero alignment padding
    `-- optional Authenticode certificate table
```

The parser accepts the BZip2 boundary only when the following record has a valid RFC 1950 header and the preceding member expands within 64 MiB to a valid PE. It indexes zlib candidates from their four-byte length prefixes, walks backward from physical EOF or a validated pre-certificate boundary to recover a contiguous payload chain, and accepts only the nearest small metadata record whose Windows-1252 CRLF lines form safe relative paths with exactly one name per payload. This relationship prevents zlib-looking bytes inside compressed data from becoming catalog entries.

The classic identity record uses Windows-1252 and form-feed delimiters. Observed 2.5.3 fields contain publisher, publisher URL, display name, package URL, display version, OLE Automation release day, copyright, display-icon filename, readme filename, license filename, x86 support-DLL filename, machine and user installation destinations, machine and user menu destinations, description, and additional text. These positions must not be passed to the later UTF-8 identity decoder because fields 7 through 10 have different meanings.

The classic file catalog starts immediately after the filename-list record. Each entry contributes a 32-bit offset, a 32-bit observed value, an eight-byte observed value, a 32-bit expanded size, and a CRC32. Auxiliary display-icon, readme, license, and x86 support-DLL payloads use `0xFFFFFFFF` offsets because their zlib records precede the table. The parser locates each one through its unique expanded-size and CRC pair. Ordinary offsets must equal the recovered trailing payload chain. The byte immediately after the six parallel catalog columns begins the first component's destination forest. It is not merely a one-record catalog suffix.

Classic payload extraction covers the complete auxiliary and ordinary file catalog. The records immediately before the filename catalog also expose component flags, one-byte-length Windows-1252 names, earlier-component requirement indexes, and descriptions. One recursive destination forest follows for every component in catalog order. A byte below `0xFE` is a Windows-1252 folder-name length. Root names such as `%APPFOLDER%`, `%APPMENU%`, and `%DESKTOP%` are variable destinations, while nested names append to the parent path. `0xFE` attaches the following length-prefixed zlib item stream to the current folder and closes that node list. `0xFF` closes a list without an item stream. Flat file records use an `0x80`-family opcode and a 16-bit file index. `0x40` records contain a target file index, three one-byte-length Windows-1252 strings, flags, and a reference. `0x20` records contain URL, label, flags, and reference fields. The parser therefore recovers every item's component and full destination, including nested folders and separate Start Menu and desktop routes. After the final component forest, the parser recognizes a classic registry stream only when it begins with opcode `0x01`, a NUL-terminated Windows-1252 `HKEY_*` root, and consumes the complete record. Child-key opcode `0x01`, separator `0x1F`, value-name opcode `0x02`, string opcode `0x04`, DWORD opcode `0x05`, and branch terminator `0xFF` are supported. Classic file associations use a one-byte count, form-feed-terminated Windows-1252 description and extension, one x86 icon index/resource pair, and repeated action name, x86 executable index, and parameter records. Prerequisites and completion records remain unresolved.

The 2.5.x setup runtime contains a dedicated built-in 32-bit HKLM uninstall-key path. A controlled 2.5.3 installation confirms that the key name is the package identity `DisplayName`, while the registered `DisplayName` concatenates publisher, package name, and version. Classic ARP writes only `DisplayName` and `UninstallString`. It does not add the later Publisher, DisplayVersion, InstallLocation, NoModify, NoRepair, EstimatedSize, or InstallDate values. The uninstaller command is `%WINDOWS%\UnDeploy.exe "<MachineInstallLocation>\Deploy.log"`, and the runtime also records the log under a value named for the ProductCode below 32-bit `Software\JGsoft\DeployIT`. `Stub` remains runtime-generated source-path evidence. Explicit Registry-tab uninstall writes remain separately decoded and projected when present. The classic runtime contains no unattended switch parser or referenced slash-token route, so 2.5.x media is interactive-only.

The first eight control-header bytes after the LZMA properties form a platform bitset. Controlled current-builder outputs identify `0x80` as Windows 7, `0x0100` as Windows 8, `0x0200` as Windows 8.1, `0x0400` as Windows 10, `0x0800` as Windows 11, and bit 63 as future Windows releases. `Header70` and `Header74` store UInt16 minimum and maximum Windows 10 version codes. `Header74` also stores Windows 11 range fields at package-relative offsets `0x11` and `0x13`. `Header66` predates both range pairs, so those bytes must not be interpreted as operating-system bounds. Older platform bits remain raw until separately verified.

`Header74` stores a compiled expiration year, month, and day at package-relative offsets `0x32`, `0x34`, and `0x36` as UInt16 values. A zero date disables expiration. When enabled, `0x38` is the absolute offset of the UTF-16LE expiration message and `0x3C` is its UInt16 character count. `Header70` shifts these fields four bytes earlier and `Header66` shifts them eight bytes earlier. The message must fit between the last runtime core and the language block. Both fixed-date and days-after-release projects compile to this final date and cannot be distinguished afterward.

The structured identity block contains form-feed-delimited UTF-8 fields. Fields 0 through 6 hold publisher, publisher URL, application name, application URL, version, OLE Automation release day, and copyright. Fields 7 through 10 hold the readme filename, license filename and policy marker, x86 support-DLL filename, and x64 support-DLL filename. The first byte of field 11, the machine application path, is a route marker (separate from the path): `0x01` selects machine scope, `0x02` selects user scope, `0x03` permits both, and `0x06` selects user scope while requiring administrative rights. Marker `0x06` intentionally shares package-control scope byte `1` with machine media, so registry hive selection must use the identity route. Fields 12 through 18 contain user application, common-files, publisher-common, machine/user menu, and common/user data locations.

### Data blocks

DeployMaster reuses one signed-size framing convention for metadata. All integers are little-endian and offsets are absolute unless noted otherwise.

```text
Offset  Size  Field
------  ----  -------------------------------------------------------
+0x00      4  Size, Int32
              0: empty block
             <0: stored byte count is -Size; bytes begin at +0x04
             >0: expanded byte count; CompressedSize follows
+0x04      4  CompressedSize, Int32, present only when Size > 0
+0x08      n  raw-LZMA bytes, using the package-level 5-byte properties
```

Each decoder receives the next structural boundary and an expanded-size limit. A block cannot consume the following record, and its decoded length must equal the declared positive size.

### Trailing records

After associations, one byte is a .NET Framework compatibility mask: bits `0x01`, `0x02`, `0x04`, `0x08`, and `0x10` represent versions 1.0, 1.1, 2.0, 3.0, and 3.5, while `0x20` enables the 4.x family. The next byte selects the minimum 4.x release from 4.0 through 4.8.1. A data block follows with bare-CR positional fields for an optional automatic-installer filename and fallback download URL, followed by a 16-byte observed state record. A bounded signed custom-prerequisite count follows. Every custom prerequisite has a compressed text descriptor and 16 observed bytes. The parser preserves undocumented positions without assigning guessed semantics.

Completion flags gate x86/x64 post-install file indexes and one argument block. The same tail stores architecture-specific pre-uninstall file indexes, arguments, and uninstall-shortcut settings. The final update flag byte uses `0x01` for delete-obsolete-files behavior, `0x02` for a patch package requiring a compatible previous release, `0x04` for blocked window classes, and `0x08` for blocked window captions. A UInt16 OLE Automation day follows, then each enabled variable-length field appears as a normal data block in patch text, class, caption order. File indexes are resolved to catalog names in `ExecutedPayloads`.

## Metadata projection

### Components and install tree

The component block begins with a byte count. Each component contains a length-prefixed UTF-8 name, a flag byte, a byte requirement count and requirement indexes, then a UTF-8 description. Flag bit `0x02` means installed by default and bit `0x01` means user-selectable.

One install-tree data block contains a recursive tree for every component in catalog order. A marker below `0xFE` is the UTF-16LE character count for a directory name, followed by a create-empty flag and nested records. `0xFE` starts an item list and `0xFF` terminates the current list or directory. The parser currently decodes file items (`0x80` family), file shortcuts (`0x40`), and URL shortcuts (`0x20`). Every file reference is checked against the catalog. For a file item, opcode bits `0x00` through `0x02` select always overwrite, overwrite if newer, or never overwrite, and opcode bit `0x04` keeps the file during uninstall. The following flag byte uses `0x01` for x86 applicability and `0x02` for x64 applicability. Both can be set. Flag bit `0x10` gates the following optional argument string. These mappings are verified by controlled single-field builder output (never inferred from shipped filenames).
