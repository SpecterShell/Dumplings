# CreateInstall binary format

See the [family overview](overview.md) for supported formats and source references.

## Binary structure

### Offset conventions

PE section offsets are absolute file offsets obtained from `PointerToRawData`. Launcher fields are relative to the physical setup file unless stated otherwise. GE object offsets are relative to the decoded GE program. GEA catalog and payload offsets are relative to the GEA volume or its logical multi-volume data space. All documented integers are little-endian except where a linked data format defines otherwise.

### PE and launcher

The supported setup contains exactly one `.gentee` section and one `Gentee Launcher\0` header in the bounded launcher search region.

```text
PE image
+-- headers and ordinary runtime sections
`-- .gentee
    +-- RuntimeSize bytes: linked Gentee launcher/runtime
    `-- ProgramRangeSize bytes: stored GE program or [ExpandedSize][LZGE data]
```

```text
Launcher-relative  Size  Field
-----------------  ----  -----------------------------------------
0x00                 15  `Gentee Launcher\0`
0x1A                  1  Packed flag
0x1D                  4  RuntimeSize, uint32
0x21                  4  ProgramRangeSize, uint32
0x2D                  4  recorded absolute launcher offset, uint32
```

The signature search covers at most the first 128 KiB of the file. The parser requires the recorded offset to equal the located header offset. `RuntimeSize` and `ProgramRangeSize` must fit the raw `.gentee` section. A packed program begins with a four-byte expanded size followed by LZGE data. A stored program begins directly with the GE header.

### GE header

```text
GE-relative  Size  Field
-----------  ----  -----------------------------------------------
0x00            4  magic `47 45 00 00` (`GE\0\0` as uint32 0x4547)
0x04            4  reserved or build field retained by the runtime
0x08            4  Gentee CRC32 over [0x0C, ProgramSize)
0x0C            4  HeaderSize, uint32
0x10            4  ProgramSize, uint32
0x14            1  major version, supported value 4
0x15            1  minor version
HeaderSize   ...   serialized object records through ProgramSize
```

Gentee seeds CRC with `0xFFFFFFFF` and does not apply a final inversion. The parser computes standard CRC32 over the same half-open range and XORs the result with `0xFFFFFFFF` before comparing it with the stored value.

### GE object records

```text
+----------------------+ object start
| Type                 | byte
+----------------------+
| Flags                | uint32 LE
+----------------------+
| RecordSize           | BWD
+----------------------+
| Name                 | optional UTF-8 NUL string when GHCOM_NAME
+----------------------+
| Type-specific body   | bounded by object start + RecordSize
+----------------------+ next object
```

`GHCOM_NAME` is `0x0001` and `GHCOM_PACK` is `0x0002`. Every observed CreateInstall object sets the packed-size form. The leading resource object has no VM object ID; later records receive sequential IDs beginning at 1024. The parser requires every object to end within `ProgramSize` and the final object to end exactly at it.

BWD values use one to five bytes. A lead from 0 through 187 is the value. Leads 188 through 253 read one following byte and compute `255 * (lead - 188) + next`. Lead 254 reads a following `uint16`; lead 255 reads a following `uint32`.

### Function bytecode and imports

Function records contain variable descriptors, parameter and local-variable groups, and commands. Generic operand widths come from Gentee's 218-entry command-shift table. Literal-load commands have explicit raw or BWD-delimited payloads. Object IDs at or above 1024 are direct calls to linked functions.

Imported libraries are object type 8 records. `GHIMP_LINK` (`0x0100`) introduces an embedded library byte range. External functions are object type 4 records; `GHEX_IMPORT` (`0x080000`) ends the record with an import object ID and original UTF-8 function name. The parser indexes these relationships but never loads a library.

### Project list framing

`MAINVAR` and operation lists live in an initialized Gentee `buf` and are referenced by bytecode offsets.

```text
+----------------------+ list-relative offset
| RowCount             | uint32 LE
+----------------------+
| Field 0              | UTF-8 NUL string
+----------------------+
| Field 1 ... N        | fixed count for the selected route
+----------------------+
| next row             | same field count
+----------------------+
```

Detection requires a two-field `MAINVAR` table with `progname`, `ver`, `compname`, `setuppath`, `uninstexe`, and `silentpar`. Other offsets are decoded only from a matching call route and fixed row schema. The parser does not scan arbitrary buffers for plausible strings.

### GEA header

```text
GEA-relative  Size  Field
------------  ----  -----------------------------------------------
0x00             4  `47 45 41 00` (`GEA\0`)
0x04             2  VolumeNumber, uint16
0x06             4  UniqueID, uint32
0x0A             1  MajorVersion: 1 or 2
0x0B             1  MinorVersion
0x14             4  Flags, uint32
0x18             2  VolumeCount, uint16
0x1A             4  HeaderSize, uint32
0x1E             8  SummarySize, int64
0x26             4  InfoSize, uint32
0x2A             8  ArchiveFileSize, int64
0x32             8  VolumeSize, int64
0x3A             8  LastVolumeSize, int64
0x42             4  MovedSize, uint32
0x46             3  memory, block, and solid multipliers
0x49           var  volume pattern, password table, and file catalog
```

The fixed packed prefix is 73 bytes. `GEAH_PASSWORD` adds password CRC records. `GEAH_COMPRESS` stores the descriptor table as LZGE data. File descriptors inherit selected attributes, group, password, and folder values from the preceding record according to flags.

### File and block records

GEA1 uses 32-bit packed and expanded sizes; GEA2 uses 64-bit sizes. A file descriptor also carries flags, FILETIME, Gentee CRC32, group ID, password ID, folder/name data, and block metadata.

```text
+----------------------+ block start
| Order                | byte
+----------------------+
| CompressedSize       | uint32 LE for GEA1, uint64 LE for GEA2
+----------------------+
| CompressedData       | CompressedSize bytes
+----------------------+ next block
```

After clearing protection bit `0x80`, the high nibble identifies Store (`0`), LZGE (`1`), or Gentee PPMd-I (`2`). The low nibble plus one is the order. Store writes its declared bytes. LZGE can retain the preceding dictionary only for order one. PPMd keeps its model across solid continuation blocks and starts a fresh range stream for each block. Expanded length and Gentee CRC32 are checked before an entry is accepted.

### Multi-volume address space

Each companion begins with `[GEA\0][VolumeNumber:uint16][UniqueID:uint32]`. The main header's printf-style pattern receives a one-based display number, while the companion field stores a zero-based volume number.

```text
logical payload stream
+-- ordinary main-volume data
+-- companion 1 body
+-- companion 2 body
+-- ...
`-- MovedSize bytes physically stored after the main variable header
```

The parser resolves a requested logical range into only the required physical slices. It validates companion path containment, magic, number, unique ID, declared size, order, and total logical coverage before opening payload streams.

### Gentee launcher header

The parser searches only a bounded prefix for one `Gentee Launcher\0` signature and verifies that the header's recorded file offset points back to that signature. `linkhead` is packed, so multibyte fields are unaligned.

```text
Base               Offset  Size  Field
-----------------  ------  ----  -----------------------------------------------
launcher signature 0x00    15    ASCII `Gentee Launcher\0`
launcher signature 0x1A     1    Packed-program flag
launcher signature 0x1D     4    RuntimeSize, uint32 LE
launcher signature 0x21     4    StoredProgramSize, uint32 LE
launcher signature 0x2D     4    HeaderFileOffset, uint32 LE
```

The compiled program begins at `.gentee.RawOffset + RuntimeSize`. When the packed flag is set, the range starts with `ExpandedSize:uint32 LE` followed by one LZGE stream. All ranges must remain inside the section and under the configured GE program limit.

### GE 4 program

```text
Base       Offset  Size      Field
---------  ------  --------  ---------------------------------------------
GE program 0x00       4      Magic: 47 45 00 00 (`GE\0\0` as uint32 0x4547)
GE program 0x0C       4      HeaderSize, uint32 LE
GE program 0x10       4      ProgramSize, uint32 LE
GE program 0x14       1      MajorVersion, currently 4
GE program 0x15       1      MinorVersion
GE program HeaderSize ...    serialized object records
```

Each object record is `[Type:byte][Flags:uint32 LE][RecordSize:BWD][optional UTF-8 NUL name][payload]`. BWD is Gentee's bounded variable-width unsigned integer: leads 0 through 187 are the value, 188 through 253 mean `255 × (lead − 188) + next_byte`, 254 reads a following uint16, and 255 reads a following uint32. The multiplier is 255, matching the reference `load_bwd` code and not its own comment, which claims 256. Record flags carry `GHCOM_NAME` (0x0001) and `GHCOM_PACK` (0x0002). The reference loader reads the record size as raw uint32 when `GHCOM_PACK` is clear, but CreateInstall's compiler always sets `GHCOM_PACK`, so every observed record size is BWD-encoded. The leading resource object has no VM object ID. Later objects receive sequential IDs beginning at 1024 (`KERNEL_COUNT`). Relevant object types are bytecode functions, global variables, and the resource record. The parser verifies the GE header CRC the same way the reference `ge_load` does: Gentee `crc()` covers the half-open range `[12, ProgramSize)` with seed 0xFFFFFFFF and no final inversion, so the standard CRC32 of that range XORed with 0xFFFFFFFF must equal the stored header CRC.

Bytecode functions begin with a return-variable descriptor, parameter count and descriptors, grouped local variables, and commands. The parser decodes only source-grounded command operand forms and caches the result per function. Kernel command identifiers and the operand-width table are byte-identical to the reference `cmdlist` shift table (218 entries from `CNop`): shifts 7 (`SH1_3`) and 11 (`SH2_3`) read two BWD operands; shifts 3 (`SHN1_2`), 5 (`SH0_2`), and 8 (`SH1_2`) read one. Literal-prefixed opcodes are `CByload` 25 (ubyte), `CShload` 26 (ushort), `CDwload` 27 (uint), `CCmdload` 28 and `CPtrglobal` 85 (BWD ID), `CResload` 29 (BWD resource ID), `CQwload` 30 (ulong), `CDwsload` 31 (BWD count then that many 4-byte entries), `CDatasize` 34 (BWD length then raw bytes), and `CAsm` 93 (BWD count then 4 × count bytes). Object IDs at or above 1024 inside bytecode are direct calls to compiled functions. Function names and object IDs may be stripped or change during linking, so handlers are identified from parameter counts, literal signatures, call relationships, and validated list shapes.

Imported native functions retain stronger identity than linked GE routines. An object type 8 import record contains a NUL-terminated UTF-8 library name and, when `GHIMP_LINK` (0x0100) is set, a `LinkedSize:uint32 LE` followed by that many embedded library bytes. An object type 4 external-function record begins with the return and parameter variable descriptors; when `GHEX_IMPORT` (0x080000) is set, it ends with `ImportObjectId:BWD` and the original NUL-terminated UTF-8 function name. The parser validates these record boundaries and indexes the library/function relationship but never loads or executes an embedded DLL. This evidence distinguishes operations such as scheduled-task creation, INI mutation, and service control after ordinary GE function names have been stripped.

### Project data lists

CreateInstall's generator serializes project settings into one initialized Gentee `buf`, conventionally called `g_list`. Each referenced table uses this framing:

```text
+----------------------+ table offset
| RowCount             | uint32 LE
+----------------------+
| Field 0              | UTF-8, NUL terminated
+----------------------+
| ...                  | fixed field count for this route
+----------------------+
| final field          | UTF-8, NUL terminated
+----------------------+
| next row             | same fixed field count
+----------------------+
```

`MAINVAR` is a two-field name/value table. Detection requires the source-consumed keys `progname`, `ver`, `compname`, `setuppath`, `uninstexe`, and `silentpar`. Other tables are accepted only at offsets referenced by bytecode and only when their field count and value domains match one source-backed operation route.

Deterministic `#name#` macros are expanded recursively with a depth limit. Known shell-folder macros become manifest-safe environment paths. Unknown macros remain explicit unresolved evidence; arbitrary Gentee expressions are not executed.

### GEA archive

The parser searches the PE overlay for `GEA\0` candidates without requiring alignment. It validates the header, catalog and logical ranges before returning a layout. Per-block framing and decoded payload integrity are checked when the blocks are read.

```text
Base       Offset  Size  Field
---------  ------  ----  ---------------------------------------------
GEA header 0x00       4  Magic: 47 45 41 00 (`GEA\0`)
GEA header 0x04       2  VolumeNumber, uint16 LE
GEA header 0x06       4  UniqueID, uint32 LE
GEA header 0x0A       1  MajorVersion
GEA header 0x0B       1  MinorVersion
GEA header 0x14       4  Flags, uint32 LE
GEA header 0x18       2  VolumeCount, uint16 LE
GEA header 0x1A       4  HeaderSize, uint32 LE
GEA header 0x1E       8  SummarySize, int64 LE
GEA header 0x26       4  InfoSize, uint32 LE
GEA header 0x2A       8  ArchiveFileSize, int64 LE
GEA header 0x32       8  VolumeSize, int64 LE
GEA header 0x3A       8  LastVolumeSize, int64 LE
GEA header 0x42       4  MovedSize, uint32 LE
GEA header 0x46       3  memory, block, and solid multipliers
```

GEA1 file records use 32-bit little-endian expanded and compressed sizes. GEA2 uses 64-bit sizes. Both carry flags, FILETIME, CRC32, group ID, folder and name strings, and one or more block descriptors.

```text
+----------------------+ block start
| Order                | byte
+----------------------+
| CompressedSize       | uint32 LE in GEA1, uint64 LE in GEA2
+----------------------+
| CompressedData       | CompressedSize bytes
+----------------------+
```

The order byte contains the protection bit (0x80), a compression method in the high nibble after the protection bit (0 store, 1 LZGE, 2 PPMd), and an order-minus-one low nibble. The reference `geadfile.g` masks the protection bit, shifts the method out of the high nibble, and adds one to the low nibble. LZGE uses the retained prefix only for order-one blocks. An order-one PPMd block continues the retained model with a fresh range stream. Compressed blocks expand to `min(blocksize, remaining file size)`. Stored blocks copy their declared block bytes. Expanded size and Gentee's unfinalized CRC32 (standard CRC32 XOR 0xFFFFFFFF) are checked for each file written. The historical full-extraction sweep of 24 cached official builders is corpus evidence across GEA1 and GEA2; it does not guarantee coverage for production media or all intervening releases.

The GEA reading in the parser matches the reference `gead.open` field for field: the 73-byte packed `geavolume` + `geahead` prefix, the volume pattern string, the `GEAH_PASSWORD` count plus password CRC array, `GEAH_COMPRESS` LZGE-coded file descriptions with stateful inheritance of attributes, group, password, and folder between descriptors, and the moved region stored physically before ordinary data while forming one logical compressed stream.

For spanned media, every companion begins with a ten-byte `[GEA\0][VolumeNumber:uint16 LE][UniqueID:uint32 LE]` header. The main header pattern contains exactly one supported printf-style `%i`, `%d`, or `%u` placeholder; CreateInstall passes the one-based display number, while the stored companion `VolumeNumber` remains zero-based. A logical data range is translated across ordinary main-file data, each companion body in ascending volume order, and finally `MovedSize` bytes stored immediately after the main variable header. Companion magic, number, unique ID, declared size, path containment, and total logical length are validated before extraction. Missing companions leave the file catalog available and set `AllVolumesAvailable=false`; a present mismatched or truncated companion is an integrity failure. The parser opens companion streams only for slices that cross them and never concatenates the complete volume set in memory.

Password-protected data is not decrypted. Unknown compression methods remain non-expandable diagnostics.
