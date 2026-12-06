# Astrum InstallWizard binary format

See the [family overview](overview.md) for supported formats and source references.

Footer fields are unsigned big-endian values. The enclosing footer pointer, signature length, and trailer magic use little-endian words. Configuration and operation tables use bounded big-endian readers and Windows-1252 strings. File offsets are absolute unless a field is explicitly described as record-relative or logical-stream-relative.

## Binary structure

### Physical layers

```text
PE image
+-- DOS, COFF, optional headers, sections, resources, and manifest
+-- native runtime option table
`-- logical Astrum overlay
    +-- protected configuration
    +-- optional pre-catalog UI/resource ranges
    +-- installation-item table
    +-- file records and payload members
    +-- generated-uninstaller GZip member
    +-- 0xE8 or 0xEC footer
    +-- optional magic 3E 2D 1C 0B 78 56 34 12
    `-- optional PE certificate alignment and WIN_CERTIFICATE table
```

The logical end is physical EOF for unsigned media or the validated PE security-directory offset for signed media after removing at most eight zero alignment bytes. A trailer candidate is accepted only when its footer self pointer, configuration range, installation-item range, file count, and exact file-catalog endpoint agree.

### Footer profiles

| Field | `astrum-1` offset | `astrum-2` offset | Meaning |
| --- | ---: | ---: | --- |
| ConfigurationOffset | `0x00` | `0x00` | absolute protected-configuration start |
| ConfigurationSize | `0x04` | `0x04` | protected byte count |
| UninstallerCompressedSize | `0xA4` | `0xA8` | generated-uninstaller GZip length, zero when absent |
| UninstallerOffset | `0xA8` | `0xAC` | absolute uninstaller member start |
| InstallationItemCount | `0xAC` | `0xB0` | installation-item record count |
| InstallationItemOffset | `0xB0` | `0xB4` | absolute table start |
| InstallationItemSize | `0xB4` | `0xB8` | complete table byte length |
| FileCount | `0xB8` | `0xBC` | file-record count |
| FileOffset | `0xBC` | `0xC0` | absolute first file record |
| PayloadSize | `0xC0` | `0xC4` | observed aggregate stored payload size |
| ExpandedSize | `0xC4` | `0xC8` | observed aggregate expanded payload size |
| InstalledSize | `0xC8` | `0xCC` | observed installed-size value |
| SelfPointer | `0xE4` | `0xE8` | absolute footer start |

The two profiles use 60-byte and 64-byte file descriptors respectively. The 2.x descriptor adds a condition word at index 15. Descriptor words 8 and 9 contain the high and low `VS_FIXEDFILEINFO` version halves when neither is `0xFFFFFFFF`; word 10 then packs code page in the high word and language ID in the low word.

### Protected configuration

```text
protected bytes
+-- transformed configuration bytes      length - 10 bytes
+-- step                                 1 byte
+-- initial accumulator                  1 byte
`-- cyclic checksum                      8 bytes
```

The runtime transform is applied twice around integrity checks. The parser requires both checks and an exact structural parse after decoding. A checksum failure cannot fall through to treating the bytes as plaintext. Decoded strings are length-bounded Windows-1252 values and collection counts are checked before allocation.

Configuration starts with recursive registry records, shortcuts, INI operations, text operations, file operations, variables, interactive operations, identity strings, and generation-dependent option data. `Legacy1` stops interactive records after execute count. The 2.x route adds flags, a custom message, a condition, and a post-interactive table.

The configuration is protected twice by the same checksum and byte transform. Each layer has this shape:

```text
+------------------------------+
| encoded data                 | length - 10 bytes
+------------------------------+
| step                         | 1 byte
+------------------------------+
| initial accumulator          | 1 byte
+------------------------------+
| cyclic checksum[8]           | 8 bytes
+------------------------------+
```

The checksum starts as eight zero bytes and adds each byte before the checksum into slot `index % 8`, modulo 256. For decoding, the accumulator is incremented by `step` modulo 256 before each output byte; that accumulator is subtracted from the encoded byte modulo 256. The final ten bytes are removed. The resulting block is validated and decoded a second time.

### Installation-item and file records

Installation-item groups bind authored feature names and selection state to file-record indexes. Physical file identity comes from the catalog record (filenames alone are ambiguous because several items can reuse names or destinations under different conditions).

```text
file record
+-- path and destination expression
+-- compression and expected-size fields
+-- absolute or logical payload offset
+-- installation-item index
+-- attributes and version-resource words
+-- 2.x condition word
`-- stored bytes: GZip member or exact stored range
```

GZip records are bounded to the descriptor range. The decompressor verifies member checksum and length, and extraction compares the output with the expected size. Stored records copy exactly the declared byte count. A payload cannot consume the next record even if its compressed stream would continue.

### Tiny wrappers

```text
outer PE
+-- bounded GZip member -> complete inner Astrum PE
`-- descriptor[96]
    +-- reserved zero prefix[64]
    +-- version:u32 LE = 1
    +-- reserved:u32 LE = 0
    +-- silentExtraction:u32 LE
    +-- reserved:u32 LE = 0
    +-- reserved:u32 LE = 0
    +-- physicalFileLength:u32 LE
    +-- outerOverlayOffset:u32 LE
    `-- compressedEnd:u32 LE = descriptor offset
```

`silentExtraction=1` identifies the tiny route and zero identifies tiny-verbose. The descriptor flags, ranges, GZip framing, output size, and complete inner Astrum structure must all validate. Marker strings or a generic GZip overlay are insufficient.

### Spanned media

Spanned 2.x media is one virtual address space. The setup EXE contains the beginning and footer-owned end. Caller-supplied companion files fill the missing middle range in explicit order. Their aggregate length must equal the catalog gap exactly. The parser uses a disk-backed seekable composite and records per-file `VolumeOffsets`. It never searches adjacent directories for guessed companions.

### Raw ranges

Footer pointers do not name every compiled dialog or image range before the catalog. Raw extraction subtracts all owned ranges from the validated logical overlay and exports the remaining bounded gaps under `_astrum\pre-catalog`. Those bytes remain untyped until controlled builds or runtime code establishes their grammar.

### Container layers

```text
physical installer
+-- PE image
|   +-- DOS/COFF/optional headers
|   +-- executable sections
|   +-- version resources and application manifest
|   `-- optional security-directory pointer
+-- Astrum logical overlay
|   +-- twice-protected configuration block
|   +-- optional UI/runtime ranges
|   +-- generated-uninstaller GZip member
|   +-- installation-item table
|   +-- file descriptors and payload members
|   +-- footer route table
|   +-- footer pointer
|   +-- optional short signature block
|   `-- optional late-1.x/2.x trailer magic
`-- optional Authenticode certificate table
```

Ordinary PE data directories use RVAs. The security directory is exceptional: its address is an absolute file offset. For signed media the parser begins at that offset, removes at most eight zero alignment bytes, and resolves the Astrum trailer immediately before it. The certificate is outside the logical Astrum image.

### Trailer and footer pointer

Late observed 1.x and all tested 2.x media end their logical image with two little-endian unsigned 32-bit values: `0x0B1C2D3E` and `0x12345678`. Their physical bytes are `3E 2D 1C 0B 78 56 34 12`. Archived 1.80 through 1.95.4 media omit these eight bytes while retaining the same signature-length and footer-pointer suffix.

```text
Magic-bearing suffix
Offset from logical end             Size  Encoding  Field
----------------------------------  ----  --------  ---------------------------------------------
-0x08                                  8  LE        trailer magic
-0x0C                                  4  LE        optional signature-block byte count
-0x10-signatureLength                  4  LE        absolute footer offset

Legacy no-magic suffix
Offset from logical end             Size  Encoding  Field
----------------------------------  ----  --------  ---------------------------------------------
-0x04                                  4  LE        optional signature-block byte count
-0x08-signatureLength                  4  LE        absolute footer offset
```

`0xFFFFFFFF` in the signature-length slot means no optional signature block. Other values are accepted only through 1000 bytes. The footer length is the distance from its absolute offset to the pointer slot and selects the generation profile: exactly `0xE8` bytes for 1.x or `0xEC` bytes for 2.x. A no-magic route is accepted only with the 1.x footer, exact `Astrum InstallWizard` and `Thraex Software` identity inside the PE image, valid double-protected configuration, and complete catalogs.

### Tiny wrapper

The documented `/tiny` and `/tinyverbose` builder switches replace the normal setup runtime with a small PE self-extractor. One GZip member starts exactly at the outer PE overlay and expands to a complete ordinary Astrum installer. A 96-byte little-endian descriptor follows the member.

```text
tiny wrapper
+-- PE32 self-extractor through outer overlay offset
+-- GZip member: complete inner Astrum installer
`-- descriptor[96]
    +-- reserved zero prefix[64]
    +-- version:u32 LE = 1
    +-- reserved:u32 LE = 0
    +-- silentExtraction:u32 LE
    +-- reserved:u32 LE = 0
    +-- reserved:u32 LE = 0
    +-- physicalFileLength:u32 LE
    +-- outerOverlayOffset:u32 LE
    `-- compressedEnd:u32 LE = descriptor offset
```

`silentExtraction=1` identifies `/tiny`; zero identifies `/tinyverbose`. Detection binds all three offsets to physical ranges, checks the GZip magic, decompresses through a bounded disk-spilling stream, and then requires the inner file to pass the complete normal Astrum validation. Metadata and payload evidence always come from that inner installer.

### Footer route table

The verified Astrum footer is `0xE8` bytes in 1.x and `0xEC` bytes in 2.x. The configuration fields at `0x00` and `0x04` are shared. The uninstaller and catalog region begins four bytes earlier in 1.x. Route fields are unsigned big-endian 32-bit integers even though the surrounding pointer/trailer words are little-endian.

```text
Footer-relative offset  Size  Generation  Field
----------------------  ----  ----------  ------------------------------------------------
0x00                       4  both        protected configuration absolute offset
0x04                       4  both        protected configuration byte count
0xA4 / 0xA8                4  1.x / 2.x   generated-uninstaller compressed byte count
0xA8 / 0xAC                4  1.x / 2.x   generated-uninstaller absolute offset
0xAC / 0xB0                4  1.x / 2.x   installation-item count
0xB0 / 0xB4                4  1.x / 2.x   installation-item-table absolute offset
0xB4 / 0xB8                4  1.x / 2.x   installation-item-table byte count
0xB8 / 0xBC                4  1.x / 2.x   file-record count
0xBC / 0xC0                4  1.x / 2.x   first file-record absolute offset
0xC0 / 0xC4                4  1.x / 2.x   complete file-catalog and payload byte count
0xC4 / 0xC8                4  1.x / 2.x   observed aggregate expanded-size value
0xC8 / 0xCC                4  1.x / 2.x   observed aggregate installed-size value
0xE4 / 0xE8                4  1.x / 2.x   footer absolute self pointer
```

The self pointer must equal the footer's physical offset. Every routed range must end before the footer. The file-record offset plus the declared catalog/payload byte count must equal the footer offset exactly.

### Configuration records

Configuration integers are unsigned big-endian 32-bit values. Strings are null-terminated Windows-1252. Counts, strings, recursion depth, and total records are bounded before traversal.

```text
decoded configuration
+-- four recursive registry roots: HKCR, HKCU, HKLM, HKU
+-- shortcut table
+-- INI-operation table
+-- text-operation table
+-- advanced file-operation table
+-- variable table
+-- advanced interactive-operation table
+-- optional observed 2.x post-interactive table
+-- fixed package identity and destination fields
+-- prior-installation, application-version, icon, and language strings
+-- generation-specific uninstaller and language fields
`-- sparse fixed option block
```

A registry key stores a value count and repeated values, then a child count and repeated child keys. In 1.x each value contains a name, data, type, and uninstall behavior, while each child contains only its name and recursive key body. In 2.x values and children also carry optional conditions, and child keys carry uninstall behavior. Known type codes are `0=REG_BINARY`, `1=REG_DWORD`, `2=REG_SZ`, `3=REG_MULTI_SZ`, and `4=REG_EXPAND_SZ`.

Conditions begin with a big-endian operating-system mask, retained under both `Kind` and `OperatingSystemMask` for compatibility. Zero has no body. Other masks contain a bounded term count followed by left string, operator word, and right string for each term. Builder ordering establishes condition operators `0=Equals`, `1=Not equal`, `2=Greater than`, `3=Less than`, `4=Greater than or equal`, `5=Less than or equal`, and `6=Contains / Binary and`. The final operator performs case-insensitive containment for text and bitwise intersection for numbers. The parser exposes `OperatorName` but does not claim a runtime truth value without an environment.

The shortcut, INI, text, and advanced-file tables contain a generation-specific trailing field. In 1.x that UInt32 is retained as `ObservedOperationTail` without assigning condition semantics; in 2.x it selects the optional condition record and `ObservedOperationTail` is null. The advanced-interactive record is different: 1.x ends immediately after `ExecuteCount`, while 2.x appends flags, a custom message, and the normal condition envelope. Reading a legacy interactive record as the 2.x form consumes the first bytes of `ApplicationName`. Astrum 1.x has five post-shortcut system tables and omits one additional post-interactive table present in 2.x. That table is exposed conservatively as `PostInteractiveRecords`; controlled `<cs-advanced-resource>` projects do not populate it, so the parser does not claim that it describes builder Resource files. Builder runtime enum tables and compiled records establish text, file, interactive, timing, and condition names. Text opcodes `0..7` follow the help order from “Add to beginning of file” through “Replace text”; file opcodes `0..5` are Copy, Delete, Move, Rename, Make directory, and Remove directory; interactive opcodes `0..9` are Execute program, Open document, Open web site, Explore folder, Show message, End installation, Execute program and wait, Ask yes/no question, Show text box, and Assign variable value. This internal ordering differs from the builder UI, which displays “Execute program and wait” second. Astrum 1.x supports only interactive opcodes `0..7`. Timing opcodes `0..13` run from program startup through shutdown. The parser exposes source labels separately from numeric codes and treats execute opcodes `0` and `6` as `ExecutedPayloads`; BreakAlube's opcode-6 `CDM20802_Setup.exe` action is the real-media regression for the wait route. Unknown or generation-invalid enum values remain unlabeled and produce `Astrum.Operation.UnknownCode`. File associations are compiled into the registry tree and are projected from those literal writes because there is no separate association table.

Three configuration profiles are dispatched from structure. `Legacy1` starts fixed metadata directly with one application name and one company name, omits the advanced-resource table and default-language field, and stores generated-uninstaller name and command at the end of its fixed string sequence. `Early2` adds 2.x conditions and the advanced-resource table but retains that older fixed identity layout. `Modern2`, first represented by the archived 2.21.20 fixture, prefixes fixed metadata with a bounded runtime/encoding word and duplicate internal application/company names, then stores install icon, language strings, default language, generated-uninstaller path, and command as separate fields. For an `astrum-2` footer, the next big-endian UInt32 at the fixed-metadata boundary selects `Modern2` when it is at most `0xFFFF`. Otherwise the parser takes the `Early2` route. This word is a wire-layout discriminator (distinct from a builder-version number). The exact release that first emitted `Modern2` is not inferred from the gap between tested builders.

The following option offsets apply only to `Modern2` and are relative to the byte immediately after the generated-uninstaller command. Multi-byte requirement values are big-endian. The Java requirement is a variable-length NUL-terminated Windows-1252 string; `JavaEnd` means the first byte after that terminator. Fields following it must use this dynamic anchor because a selected Java version shifts every later option. The offsets were isolated through single-option controlled 2.29.50 builds. `Legacy1` and `Early2` option tails remain bounded opaque evidence so they are never decoded with offsets from a different structure.

```text
Offset  Size  Byte order  Meaning
------  ----  ----------  ---------------------------------------------
0x48       4  BE          minimum CPU speed in MHz
0x4C       4  BE          CPU manufacturer code
0x50       4  BE          combined CPU vendor mask
0x54       4  BE          CPU feature flags
0x58       4  BE          minimum memory in MiB
0x5C       4  BE          Windows-family mask: Windows 95=1, Windows 98=2, NT=4, Windows ME=8
0x60       4  BE          minimum Windows 9x build
0x64       4  BE          minimum Windows NT major version
0x68       4  BE          minimum Windows NT minor version
0x6C       4  BE          minimum Windows NT service pack
0x70       2  BE          minimum DirectX major version
0x72       2  BE          minimum DirectX minor version
0x74       4  BE          minimum display width
0x78       4  BE          minimum display height
0x7C       4  BE          minimum display bits per pixel
0x80       4  BE          minimum .NET Framework selector
0x84     var  Windows-1252 minimum Java version plus NUL terminator
JavaEnd+0x0C  4  BE       wave-playback requirement
JavaEnd+0x10  4  BE       MIDI-playback requirement
JavaEnd+0x14  4  BE       joystick requirement
JavaEnd+0x18  4  BE       User Information field flags
JavaEnd+0x68  4  BE       silent-by-default flag
JavaEnd+0x6C  4  BE       no-generated-uninstaller flag
JavaEnd+0xA9  4  BE       x64-compliance flag
JavaEnd+0xAD  4  BE       require-administrator runtime flag
end-29     1  byte        direct license-approval flag
end-25     1  byte        prohibit-silent-without-license flag
```

The .NET selector maps `1..8` to `1.0`, `1.1`, `2.0`, `3.0`, `3.5`, `3.5 SP1`, `4.0 Client`, and `4.0 Full`. The NT major/minor pairs observed from builder choices map `4.0` through `6.1` to Windows NT 4.0 through Windows 7 / Server 2008 R2. The final two license flags are relative to the end because optional auto-update strings make the intervening tail variable-length. Unassigned option bytes remain opaque evidence. The standard selected dialogs are identified in the bounded pre-catalog resource region by exact compiled resource records such as `<LangID=1>User information</LangID=1>` and `<LangID=1>License agreement</LangID=1>`; arbitrary product strings are not accepted as dialog evidence.

### Installation-item table

Installation-item records are adjacent and use big-endian unsigned integers with length-prefixed Windows-1252 text.

```text
Field                       Size
--------------------------  ---------------------------------
NameLength                  UInt32BE
Name                        NameLength bytes
Flags                       UInt32BE
DescriptionLength           UInt32BE
Description                 DescriptionLength bytes
Enabled                     UInt32BE
ExpandedSize                UInt32BE
ObservedValue1              UInt32BE
ObservedValue2              UInt32BE
InstalledSize               UInt32BE
```

The declared count must consume the installation-item table exactly. File descriptors reference these groups by zero-based index.

### File records

Each 1.x file begins with a 60-byte little-endian descriptor containing fifteen unsigned 32-bit words. Each 2.x file uses 64 bytes and sixteen words. The first fifteen words have the same routed lengths and offsets in every tested fixture; only 2.x word 15 selects a condition body. Only fields established by controlled samples are named.

```text
Descriptor word  Byte offset  Generation  Meaning
---------------  -----------  ----------  -----------------------------------------------
0                0x00         both        installation-item index
2                0x08         both        flags; bits 12-15 encode overwrite-mode index 0-4
3                0x0C         both        Windows file attributes
8                0x20         both        file-version major/minor halves, or FFFFFFFF
9                0x24         both        file-version build/private halves, or FFFFFFFF
10               0x28         both        code page/language translation when words 8-9 carry a version
11               0x2C         both        encoded destination-name byte count
12               0x30         both        volume-offset count
13               0x34         both        physical payload byte count
14               0x38         both        registration-priority index
15               0x3C         2.x         condition kind
```

```text
file record
+-- 60-byte 1.x or 64-byte 2.x descriptor
+-- optional 2.x little-endian condition body
+-- bit-permuted Windows-1252 destination name
+-- volumeOffsets[volumeCount]: UInt32LE
`-- payload[dataLength]
```

Destination-name bytes use a fixed bit permutation (no encryption). The parser reverses that transform and then applies safe extraction-path validation. When words 8 and 9 are not `0xFFFFFFFF`, they have the same high-word/low-word layout as `VS_FIXEDFILEINFO`: word 8 carries major/minor and word 9 carries build/private. Word 10 then packs the code page in its high word and language ID in its low word. When the version pair is absent, word 10 remains unlabeled observed evidence. The first two payload bytes select GZip (`1F 8B`) or stored data. A GZip member's final little-endian ISIZE is used as expected-length evidence; `GZipStream` validates the compressed stream and CRC while the shared bounded copier enforces output limits.

Single-volume records contain one offset entry. A spanned record contains one entry per physical segment, including the portion stored in the main EXE.

### Spanned logical address space

The main `.exe` retains the normal PE, configuration, installation-item table, first catalog bytes, footer, pointer, and trailer. Companion files such as `.002`, `.003`, and later contain raw continuation bytes without a separate header. Footer `fileOffset + payloadSize` points beyond the physical main-file footer and identifies the virtual footer offset.

```text
physical main EXE                  logical parser stream
+-- bytes 0 .. footerOffset       +-- same main prefix
+-- footer and trailer            +-- companion .002 bytes
`-- optional certificate          +-- companion .003 .. final volume
                                  `-- relocated footer and trailer
```

The required continuation length is `fileOffset + payloadSize - physicalFooterOffset`. It must equal the sum of every explicitly supplied companion length. The parser writes a bounded temporary logical stream as main prefix, companions in caller-provided order, then footer/trailer. It changes only the big-endian footer self pointer and little-endian trailer footer pointer to the virtual footer location. Catalog offsets, descriptors, names, and payload lengths already use the logical address space and are left unchanged.
