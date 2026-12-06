# Wise binary format

See the [family overview](overview.md) for supported formats and source references.

## Binary structure

### Container dispatch

```text
offset 0x00
+------------------------------+
| MZ                           |
+------------------------------+
| e_lfanew at DOS+0x3C         | uint32 LE
+------------------------------+
| NE or PE\0\0                 | selected host format
+------------------------------+
| host segments/sections       |
+------------------------------+
| Wise route                   | overlay, .WISE section, or nested resource PE
+------------------------------+
```

The SabreTools NE model locates the overlay for an NE host. For a resource launcher, the search for `MZ` starts is confined to the `.rsrc` raw range before the outer certificate boundary, when present. Each nested PE view extends from its candidate start to that logical end and does not stop at the `.rsrc` boundary. A nested candidate must parse as a PE and contain a validated WiseScript overlay.

### WiseScript overlay header

All integers below are little-endian. Offsets are relative to the start of the Wise overlay and move when `DllNameLength` is nonzero.

```text
Offset       Size  Field
-----------  ----  ------------------------------------------
0x00            1  DllNameLength
0x01            n  DllName, ANSI, present when n > 0
0x01+n          4  DllSize, present when n > 0
next            4  Flags
next           12  GraphicsData
next            4  WiseScriptExitEventOffset
next            4  WiseScriptCancelEventOffset
next            4  WiseScriptInflatedSize
next            4  WiseScriptDeflatedSize, includes CRC trailer
next            4  WiseDllDeflatedSize
next            4  Ctl3d32DeflatedSize
next            4  SomeData4DeflatedSize
next            4  RegToolDeflatedSize
next            4  ProgressDllDeflatedSize
next           16  SomeData7 through SomeData10 sizes
next            4  FinalFileDeflatedSize
next            4  FinalFileInflatedSize
next            4  DeclaredEof
```

The legacy header stops here. Later profiles continue:

```text
next            4  DibDeflatedSize
next            4  DibInflatedSize
next        0 or 4  InstallScriptDeflatedSize
next        0 or 4  CharacterSet
next            2  Endianness marker, 0x0008 or 0x0800
next            1  InitTextLength
next            n  InitText, ANSI
```

The candidate DIB size distinguishes the tails. If that DWORD exceeds the remaining bounded stream, it belongs to compressed data and the parser rewinds four bytes to the legacy boundary.

### Deflate member framing

Header members and InstallFile payloads use raw Deflate followed by CRC32.

```text
+------------------------------+  member offset
| raw Deflate bytes            | CompressedSize - 4
+------------------------------+
| CRC32 of inflated bytes      | uint32 LE
+------------------------------+  next member
```

The header or catalog supplies the compressed size and, where available, the inflated size. Dumplings bounds the input stream, caps output, checks any declared inflated size, and compares the calculated CRC with the trailer and any nonzero catalog CRC. If an optional header slot fails to decode and checksum at the current position, the parser records the failure and leaves the cursor unchanged. Failure of the required WiseScript member rejects the candidate.

### WiseScript InstallFile record

The decoded state machine stores one file action as:

```text
Offset  Size  Field
------  ----  ------------------------------------------
0x00       2  Flags
0x02       4  DeflateStart, payload-area relative
0x06       4  DeflateEnd, payload-area relative
0x0A       2  DOS date
0x0C       2  DOS time
0x0E       4  InflatedSize
0x12      20  operands or reserved data
0x26       4  CRC32 of inflated file
0x2A       n  destination pathname, NUL-terminated ANSI
next       n  language-dependent descriptions
next       n  source pathname, NUL-terminated ANSI
```

The absolute compressed range is `ContainerOffset + PayloadDataOffset + DeflateStart` through `DeflateEnd`. The final four bytes are the Deflate trailer CRC and are not part of the Deflate stream.

### `.WISE` MSI record

The supported Wise for Windows Installer route uses a PE section named `.WISE`.

```text
.WISE raw offset
+------------------------------+
| Wise runtime metadata        |
| +0x18 RecordLength uint32 LE |
+------------------------------+
| WIS metadata and padding     |
+------------------------------+
| D0 CF 11 E0 A1 B1 1A E1     | MSI CFB header
+------------------------------+
| complete MSI CFB             | RecordLength - 4 bytes
+------------------------------+
| CRC32 of complete MSI CFB    | uint32 LE
+------------------------------+
```

The parser requires `WIS` text in the first 4 KiB of the section and checks at most eight CFB signatures in its first MiB. It selects the first candidate with MSI root-storage CLSID `{000C1084-0000-0000-C000-000000000046}`, then checks that the declared record fits inside `.WISE` and that its trailing CRC32 matches.

### Resource launcher route

NavigatorPlus contains an outer PE and a second complete PE beginning at absolute file offset 6144 inside `.rsrc` slack. The nested PE owns the WiseScript overlay. One WiseScript InstallFile record expands to another PE with a `.WISE` section, and that section contains the authoritative MSI. These are logical execution layers. Their source bytes are not assumed to be adjacent after decompression.

### Mental model

"Wise Installer" names several related products and output formats. Classic WiseScript media is a native executable followed by a versioned overlay. The overlay begins with runtime and member sizes, then contains raw-Deflate members, a WiseScript state machine, and compressed file records. Wise for Windows Installer uses a PE `.WISE` section that contains a complete MSI database and a trailing CRC32. A vendor can also place a complete WiseScript setup inside another launcher's PE resources.

```text
distributed executable
+-- DOS MZ stub
+-- NE host, PE host, or vendor PE launcher
+-- optional PE resources and Authenticode certificate
`-- selected Wise route
    +-- WiseScript overlay
    |   +-- versioned overlay header
    |   +-- compressed runtime members
    |   +-- compressed WiseScript state machine
    |   +-- optional embedded WSE source listing
    |   `-- compressed InstallFile records
    `-- .WISE section
        +-- Wise runtime metadata
        +-- MSI CFB database
        `-- CRC32 trailer
```

Container identity, script effects, and installed-product identity are separate. A WiseScript wrapper can extract and execute a nested Wise MSI launcher. In that route the nested MSI supplies ProductCode and UpgradeCode, while the outer script controls elevation and whether command-line options reach the MSI.
