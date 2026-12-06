# QSetup binary format

See the [family overview](overview.md) for supported formats and source references.

## Binary structure

### Container layers

```text
single-file setup.exe
+-- native PE image
`-- overlay
    +-- generation preamble
    +-- optional split descriptor
    +-- repeated compressed records
    |   +-- decoded record header
    |   `-- payload bytes
    +-- generation footer
    +-- optional zero alignment
    `-- optional WIN_CERTIFICATE records

split companion
+-- generation preamble at offset zero
+-- split descriptor
+-- compressed records
`-- footer

spanned media
`-- setup.exe || .001 || .002 || ... as one logical byte stream
```

All integer fields described here are little-endian unless stated otherwise. Offsets in footers are absolute within the logical media stream. Records are physically adjacent and advance by their declared compressed length.

QSetup appends independently compressed records to a PE launcher. The overlay preamble and terminal footer changed across releases, but the record framing stayed stable in verified 1.0 through 5.0, 7.0 through 8.1, and 12.0 artifacts.

```text
PE launcher
`-- overlay
    +-- generation-specific preamble
    +-- split descriptor, optional
    +-- repeated QSetup records
    |   +-- CompressedLength, uint32 LE
    |   `-- zlib stream
    |       +-- |Name[*]?|Stamp|, ASCII
    |       +-- BodyMarker, 0x00
    |       `-- payload bytes
    +-- generation-specific footer
    +-- zero alignment, 0..7 bytes
    `-- one or more WIN_CERTIFICATE records, optional
```

Alternative media preserve the same package grammar at different physical layers:

```text
split kernel PE                         split companion
`-- overlay                             +-- generation preamble at offset 0
    +-- preamble                        +-- matching split descriptor
    +-- descriptor with companion size  +-- ordinary zlib records
    `-- zero-record footer              `-- footer with OverlayOffset = 0

spanned media
+-- setup.exe: first byte range
+-- setup.exe.001: immediate continuation
+-- setup.exe.002: immediate continuation
`-- ...: no per-part header

non-SFX media
+-- setup kernel containing Setup.txt
`-- exact external payload or payload._z files named by SET_COPY_FILES
```

The NUL after the pipe-delimited record header is framing. It must be consumed before exporting the payload; retaining it turns `MZ`, `BM`, and other file signatures into invalid `00 4D 5A`, `00 42 4D`, and equivalent output.

### Preamble routes

QSetup 1 and 2 start with the first record.

```text
Base       Offset  Size  Field
---------  ------  ----  -----------------------------------------
[overlay]  0x00    4     First CompressedLength:u32
[overlay]  0x04    N     First zlib member
```

QSetup 3 through 6 use a double-pipe preamble.

```text
Base       Offset  Size  Field
---------  ------  ----  -----------------------------------------
[overlay]  0x00    4     FormatVersion:u32
[overlay]  0x04    2     ASCII "||"
[overlay]  0x06    4     PreambleLength:u32
[overlay]  0x0A    N     UTF-8 pipe-delimited preamble
```

QSetup 7 and later add an explicit compression-format byte.

```text
Base       Offset  Size  Field
---------  ------  ----  -----------------------------------------
[overlay]  0x00    4     FormatVersion:u32
[overlay]  0x04    1     CompressionFormat:u8
[overlay]  0x05    4     PreambleLength:u32
[overlay]  0x09    N     UTF-8 pipe-delimited preamble
```

The UTF-8 preamble begins and ends with a pipe and contains an executable-name field. Its remaining fields are retained as evidence because labels and uses changed across releases. Every verified payload record still uses zlib. An unfamiliar format byte does not authorize another decoder.

### Split descriptor

```text
Base          Offset  Size  Field
------------  ------  ----  --------------------------------------------------------------
[descriptor]  0x00    4     DescriptorLength:u32
[descriptor]  0x04    N     |SourceDirectory|CompanionName|Mode|Secret|DeclaredLength?|
```

The kernel descriptor may declare the companion's length. The companion omits it in the observed layout. `CompanionName` must be a leaf name, decimal fields must parse exactly, and the secret is 16 through 128 lowercase ASCII letters. The parser compares preamble text, secret, and companion name, and checks the physical companion length when the kernel declares a nonzero length.

### Record framing

```text
Base      Offset  Size  Field
--------  ------  ----  ------------------------------------------
[record]  0x00    4     CompressedLength:u32
[record]  0x04    N     complete RFC 1950 zlib member
[decoded] 0x00    M     |Name[*]?|Stamp|, ASCII, maximum 4096 bytes
[decoded] M       1     BodyMarker = 0x00
[decoded] M+1     ...   payload bytes
```

`*` marks a required physical record. `Name` cannot contain a pipe or `*`; `Stamp` is decimal text. The NUL is framing and is consumed before extraction. Enumeration inflates only the bounded header. `Setup.txt`, selective analysis, and explicit extraction read payload bytes under their own output limits.

```text
Base      Offset  Size  Field
--------  ------  ----  ------------------------------------------
[record]  0x00    4     CompressedLength, uint32 LE
[record]  0x04    N     Complete zlib member
[decoded] 0x00    M     |Name[*]?|Stamp|, ASCII, at most 4096 bytes
[decoded] M       1     BodyMarker, 0x00
[decoded] M+1     ...   payload bytes
```

`*` marks a required physical record. Each record advances by exactly `4 + CompressedLength`. The decoder is bounded to that range and cannot consume the next record. Record names are physical catalog identities and commonly use a numeric prefix such as `00021#Composer.exe`.

The decoded header is limited to 4096 bytes, must use ASCII framing, and must end after the third pipe. `Name` cannot contain a pipe or `*`; `Stamp` is decimal text. QSetup does not store a separate expanded length in this outer frame, so callers that request content enforce their own output bound while `ZLibStream` validates the complete RFC 1950 member. Enumeration reads only the small decoded header. Payload bytes are decompressed only for `Setup.txt`, selective analysis, or explicit extraction.

### Terminal routes

QSetup 1 and 2 use a compact footer.

```text
Base      Offset  Size  Field
--------  ------  ----  ------------------------------------------
[footer]  0x00    4     RecordCount:u32
[footer]  0x04    4     OverlayOffset:u32
[footer]  0x08    4     Magic:u32 = 0x4A3B2C1D
```

QSetup 3 through 11 use the legacy 74-byte footer.

```text
Base      Offset  Size  Field
--------  ------  ----  ------------------------------------------
[footer]  0x00    4     FooterVersion:u32
[footer]  0x04    4     OverlayOffset:u32
[footer]  0x08    4     RecordCount:u32
[footer]  0x0C    4     Magic:u32 = 0x4A3B2C1D
[footer]  0x10    4     observed generation field (other than 1234)
[footer]  0x14    50    observed or reserved fields
[footer]  0x46    4     FooterLength:u32 = 74
```

QSetup 12 uses the same length with a marker-bearing profile.

```text
Base      Offset  Size  Field
--------  ------  ----  ------------------------------------------
[footer]  0x00    4     FooterVersion:u32
[footer]  0x04    4     OverlayOffset:u32
[footer]  0x08    4     RecordCount:u32
[footer]  0x0C    4     Magic:u32 = 0x4A3B2C1D
[footer]  0x10    4     Marker:u32 = 1234
[footer]  0x14    50    version-dependent fields
[footer]  0x46    4     FooterLength:u32 = 74
```

Footer offset, record count, magic, self-length, parsed endpoint, zero alignment, and complete certificate trailer must agree. QSetup 7.5 and 8.1 can carry valid certificate records that the PE security directory does not declare, so the terminal reader validates the envelope at the actual record boundary.

Each `WIN_CERTIFICATE` record contains `dwLength:u32`, `wRevision:u16`, `wCertificateType:u16`, and certificate bytes, rounded to eight bytes. Accepted revisions are `0x0100` and `0x0200`. The accepted type is PKCS signed data (`2`). A footerless stream is accepted only when records end at exact physical EOF.

### Overlay preambles

#### QSetup 1 and 2: direct records

```text
Base       Offset  Size  Field
---------  ------  ----  -----------------------------------------
[overlay]  0x00    4     First CompressedLength, uint32 LE
[overlay]  0x04    N     First zlib member
```

The parser accepts this route only when the first length is bounded and the following two bytes form a valid RFC 1950 zlib header.

#### QSetup 3 through 5: double-pipe preamble

This preamble also frames the sampled QSetup 6.0 media. Its execution-action layout is distinct.

```text
Base       Offset  Size  Field
---------  ------  ----  -----------------------------------------
[overlay]  0x00    4     FormatVersion, uint32 LE
[overlay]  0x04    2     Magic, ASCII "||"
[overlay]  0x06    4     PreambleLength, uint32 LE
[overlay]  0x0A    N     UTF-8 pipe-delimited preamble
```

#### QSetup 7 and later: versioned preamble

```text
Base       Offset  Size  Field
---------  ------  ----  -----------------------------------------
[overlay]  0x00    4     FormatVersion, uint32 LE
[overlay]  0x04    1     CompressionFormat
[overlay]  0x05    4     PreambleLength, uint32 LE
[overlay]  0x09    N     UTF-8 pipe-delimited preamble
```

The preamble begins and ends with a pipe and contains an executable-name field. QSetup 6.0 retains the double-pipe preamble used by QSetup 3 through 5 even though its Execution Engine record changed, demonstrating why container and action routes must be classified independently.

The remaining pipe fields are preserved as preamble evidence. Their labels and use changed between releases, and the parser assigns no network, update, or executable-selection meaning beyond the validated presence of an `.exe` field. `CompressionFormat` is retained for reporting. Every verified record still uses zlib, so an unfamiliar format byte does not authorize a different decoder.

#### Split-media descriptor

Current split media inserts a stored UTF-8 descriptor after the ordinary generation preamble and before the first record. A kernel descriptor has seven split fields because it includes the companion length. The companion has six because the length is already the physical stream length.

```text
Base          Offset  Size  Field
------------  ------  ----  -----------------------------------------
[descriptor]  0x00    4     DescriptorLength, uint32 LE
[descriptor]  0x04    N     |SourceDirectory|CompanionName|Mode|Secret|DeclaredLength?|
```

`CompanionName` must be a leaf filename, `Mode` and optional `DeclaredLength` are decimal, and the secret is 16 through 128 lowercase ASCII letters. The main and companion preamble texts, secrets, and companion names must match. A nonzero declared length is checked against the supplied file. The split companion starts at absolute offset zero and carries its own preamble, descriptor, records, and footer. It is not a PE.

### Terminal structures

#### QSetup 1 and 2: compact footer

```text
Base      Offset  Size  Field
--------  ------  ----  ------------------------------------------
[footer]  0x00    4     RecordCount, uint32 LE
[footer]  0x04    4     OverlayOffset, uint32 LE
[footer]  0x08    4     Magic, uint32 LE: 0x4A3B2C1D
```

#### QSetup 3 through 11: legacy footer

```text
Base      Offset  Size  Field
--------  ------  ----  ------------------------------------------
[footer]  0x00    4     FooterVersion, uint32 LE
[footer]  0x04    4     OverlayOffset, uint32 LE
[footer]  0x08    4     RecordCount, uint32 LE
[footer]  0x0C    4     Magic, uint32 LE: 0x4A3B2C1D
[footer]  0x10    4     Observed generation field (other than marker 1234)
[footer]  0x14    50    Observed or reserved fields
[footer]  0x46    4     FooterLength, uint32 LE: 74
```

#### Current QSetup: modern footer

```text
Base      Offset  Size  Field
--------  ------  ----  ------------------------------------------
[footer]  0x00    4     FooterVersion, uint32 LE
[footer]  0x04    4     OverlayOffset, uint32 LE
[footer]  0x08    4     RecordCount, uint32 LE
[footer]  0x0C    4     Magic, uint32 LE: 0x4A3B2C1D
[footer]  0x10    4     Marker, uint32 LE: 1234
[footer]  0x14    50    Version-dependent fields
[footer]  0x46    4     FooterLength, uint32 LE: 74
```

The footer offset, record count, magic, self-length, parsed record endpoint, zero alignment, and complete certificate trailer must agree. QSetup 7.5 and 8.1 samples carry a valid WIN_CERTIFICATE trailer even though the PE security directory does not declare it, so the parser validates the trailer structurally without relying only on the PE directory.

The compatibility `Footerless` route is accepted only when the record stream ends exactly at physical EOF. It receives no release label and cannot absorb trailing garbage. When a footer exists, a compact or 74-byte structure must consume the next exact bytes. The parser does not scan backward for magic and does not skip an unrecognized suffix.

Each certificate record uses the standard `WIN_CERTIFICATE` envelope: `dwLength:uint32 LE`, `wRevision:uint16 LE`, `wCertificateType:uint16 LE`, and certificate bytes, rounded to an eight-byte boundary. Revision must be `0x0100` or `0x0200` and type must be PKCS signed data (`2`). Every record through EOF must validate, including old QSetup media whose PE security directory omits the table.

### Installed payload catalog

`Setup.txt` is an ordered instruction stream. `SET_SUB_DIR` selects the destination for subsequent `SET_COPY_FILES` records. QSetup 1 and 2 separate physical record names with commas; later releases use pipes. A physical name such as `00005#PDFExec.exe` maps to the installed name `PDFExec.exe`.

Default extraction strips the resolved application root and retains the installed relative path. Targets outside the application root are placed under `_destinations\<root>`. Unresolved destinations are isolated under `_unresolved`. `-RawRecords` exports physical entries under `_qsetup\records` from the requested media layer and does not follow a nested wrapper.

`SET_SUB_DIR` is stateful. It changes the destination for following copy directives until another subdirectory directive appears. A leading decimal flag prefix before `*` is returned as `DestinationFlags` or `Flags`; observed values combine group, platform, and file-option state, but individual bits are not assigned semantics without an isolating fixture. An embedded copy descriptor resolves to a physical record. A non-SFX descriptor instead resolves an exact caller-supplied filename or `._z` form. The latter is decoded as zlib. Duplicate or ambiguous companion names fail; the parser never selects by enumeration order.

See [Installed file projection](metadata-model.md#installed-file-projection).

### Execution Engine layouts

QSetup stores execution actions as fixed pipe-delimited arrays. Setup actions use `*` sentinels and uninstall actions use `^` sentinels.

```text
Route                     Fields  Commands  Descriptor start  Argument start
------------------------  ------  --------  ----------------  --------------
LegacyFourCommand         59/60   4         20                46
TransitionalFourCommand   67      4         20                47
ModernSixCommand          73      6         20                53
```

Each enabled command descriptor occupies three fields and pairs with a three-field argument slot. QSetup 6 retains four command slots but moves the condition arguments to fields 35 through 46 and command arguments to fields 47 through 58; seven following fields are preserved as observed tail evidence. The parser projects process-launch commands and preserves host-dependent condition descriptors without evaluating them. Condition predicates are classified as filesystem, application registration, process state, service, operating system, localization, network, printer, registry, environment, hardware, dependency, user interaction, installer state, user identity, dialog state, variable state, or unknown. Each condition records whether it requires runtime state or direct user interaction. Verified layouts cover QSetup 1.0, 4.0, 5.0, 6.0, 7.0, 7.5, 8.1, 9.1, 10.0, 11.0, and 12.0.

The descriptor array and argument array are physically separate. Pairing by list position is required; looking for executable-looking strings loses the command type, wait behavior, stage, and condition owner. Recognized launch commands include application, executable, batch, MSI, shell, and DLL routes, with wait and no-wait variants. `ExecutedPayloads` records the literal command, parameters, show mode, setup or uninstall phase, stage, and whether runtime conditions still control execution. Non-launch commands are classified into file-association, registry, INI, environment, architecture-state, user-interaction, process-control, service, COM-registration, font, download, restart, Windows Installer, nested-execution, filesystem, security, restore-point, text-file, installer-control, and variable-state categories.

Modern actions expose sequence and a literal `UnConditional` mode. Legacy actions lack that explicit mode and remain conditional because their environment tests cannot be evaluated from the fixed slots alone. Unconditional setup-time `Create File Association` commands can contribute an authoritative extension. Conditional and uninstall-time forms remain system-effect evidence. A user-interaction predicate or command produces a dedicated manual-validation diagnostic. An action whose sentinel positions, field count, command enable flag, or slot geometry is malformed is retained as a structured incomplete diagnostic; the parser does not emit partially shifted output.
