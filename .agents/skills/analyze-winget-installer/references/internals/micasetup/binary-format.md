# MicaSetup binary format

See the [family overview](overview.md) for supported formats and source references.

## Binary structure

### Container stack

```text
setup.exe
+-- IMAGE_DOS_HEADER and PE signature
+-- COFF and optional headers
+-- section table
+-- IMAGE_COR20_HEADER
|   +-- metadata directory
|   `-- managed resources directory
+-- CLR metadata streams
|   +-- #~ tables
|   +-- #Strings, #Blob, #GUID, and #US heaps
|   `-- MethodDef bodies containing generated CIL
+-- managed resource blob
|   `-- length-prefixed <assembly>.g.resources
|       `-- ResourceManager records
|           +-- resources/setups/publish.7z
|           `-- resources/setups/uninst.exe
`-- optional certificate table
```

All PE and CLR integers are little-endian. RVAs are translated through the PE section table before file access. Resource-relative and metadata-relative offsets are checked with overflow-safe arithmetic before allocation or seeking.

```text
MicaSetup installer.exe
+-- DOS header and PE/COFF image
|   +-- native PE headers and section table
|   +-- IMAGE_COR20_HEADER
|   |   +-- MetadataDirectory -> CLR metadata root
|   |   `-- ResourcesDirectory -> managed resource blob
|   +-- CLR metadata
|   |   +-- #~ tables: Assembly, CustomAttribute, TypeDef, MethodDef, Property, ManifestResource
|   |   +-- #Strings and #US heaps
|   |   +-- MicaSetup.Core.Pack member references or MicaSetup.Option schema
|   |   +-- UsePack/UseOptions and UseElevated calls
|   |   `-- generated option-initializer CIL
|   +-- WPF <assembly>.g.resources
|   |   +-- ResourceManager header
|   |   +-- hash/name-position tables
|   |   +-- UTF-16 resource names
|   |   `-- data records
|   |       +-- resources/setups/publish.7z: Stream
|   |       +-- resources/setups/uninst.exe: Stream
|   |       +-- optional publish.cer, license, icon, image, font, and BAML records
|   |       `-- unsupported custom resource records retained as typed metadata only
|   `-- ordinary Win32 resources and Authenticode data
`-- no format-defining PE overlay

publish.7z
+-- configured main executable
+-- managed assemblies and runtime JSON sidecars
+-- native DLLs and other application binaries
`-- installed data files
```

### CLR header

`IMAGE_OPTIONAL_HEADER.DataDirectory[COM_DESCRIPTOR]` identifies `IMAGE_COR20_HEADER`.

```text
Offset  Size  Field
------  ----  ---------------------------------------------
0x00       4  cb, CLR header size
0x04       2  MajorRuntimeVersion
0x06       2  MinorRuntimeVersion
0x08       8  MetadataDirectory { RVA:u32, Size:u32 }
0x10       4  Flags
0x14       4  EntryPointToken or native RVA
0x18       8  ResourcesDirectory { RVA:u32, Size:u32 }
...            remaining CLR data directories
```

The metadata reader uses the Assembly, CustomAttribute, TypeDef, TypeRef, MemberRef, MethodDef, Property, MethodSemantics, ManifestResource, and related signature tables. User strings used by generated assignments come from `#US`; names and qualified type identities come from `#Strings`.

### ManifestResource linkage

An embedded `ManifestResource` row has a nil `Implementation` handle. Its `Offset` is relative to the start of the CLR managed-resource directory. A four-byte length precedes the nested resource bytes.

```text
ResourcesDirectory + ManifestResource.Offset
+-------------------------------+
| ResourceLength:u32 LE         |
+-------------------------------+
| ResourceData[ResourceLength]  |  .g.resources stream
+-------------------------------+
```

The parser enumerates embedded resource rows whose names end in `.g.resources`. It maps the CLR resource-directory RVA to a file offset, then checks each length-prefixed resource against the physical stream. The directory's declared size is checked for presence, but is not used as the per-row upper bound.

### ResourceManager stream

MicaSetup's current artifacts use ResourceManager runtime version 2. Offsets below are relative to the nested `.resources` stream.

```text
Offset  Size                         Field
------  ---------------------------  ------------------------------------------
0x00       4                         Magic:u32 = 0xBEEFCACE
0x04       4                         ResourceManagerHeaderVersion:i32
0x08       4                         BytesToSkip:i32
0x0C       BytesToSkip               reader/set type metadata
...        4                         RuntimeVersion:i32 = 2
...        4                         ResourceCount:i32
...        4                         TypeCount:i32
...        variable                  user type names
...        0..7                      padding to 8-byte relative alignment
...        ResourceCount * 4         name hashes:i32
...        ResourceCount * 4         name positions:i32
...        4                         DataSectionOffset:i32
...        variable                  name section
...        variable                  data section
```

Each name position is relative to the name section. The signed data position stored after the UTF-16LE resource name is relative to the data section.

```text
Name record
+-------------------------------+
| NameByteLength: 7-bit int     |
+-------------------------------+
| UTF-16LE name bytes           |
+-------------------------------+
| DataPosition:i32 LE           | -> data section
+-------------------------------+

Stream or byte-array data record
+-------------------------------+
| TypeCode: 7-bit int           | 32 = ByteArray, 33 = Stream
+-------------------------------+
| Length:i32 LE                 |
+-------------------------------+
| Data[Length]                  |
+-------------------------------+
```

The returned physical offset begins at `Data`, excluding the type code and length. Runtime version 1 uses an index into the preceding type-name table in place of a primitive `ResourceTypeCode`. The parser maps supported framework primitive types and leaves user-defined serialized records opaque. It never invokes `BinaryFormatter` or a custom deserializer.

### Payload archive

`resources/setups/publish.7z` is a standard 7z stream stored as a ResourceManager `Stream` value. The parser opens a bounded substream over exactly that resource and delegates archive framing to the shared SharpCompress infrastructure. A constant `UnpackingPassword` is passed only to the archive reader and is not included in returned option values, diagnostics, or logs.

The uninstaller template is another managed stream resource. Default extraction includes it only when `IsCreateUninst` is enabled. `-RawResources` exports supported resource streams and byte arrays without interpreting `publish.7z` as installed files.

### PE and CLR linkage

`IMAGE_OPTIONAL_HEADER.DataDirectory[COM_DESCRIPTOR]` points to `IMAGE_COR20_HEADER`. The CLR header's metadata directory identifies the metadata root, while `ResourcesDirectory` identifies the managed resource blob. Section RVAs must be translated through the PE section table before the parser reads either range.

```text
IMAGE_COR20_HEADER
Offset  Size  Field
------  ----  ---------------------------------------------
0x00       4  cb, CLR header size
0x04       2  MajorRuntimeVersion
0x06       2  MinorRuntimeVersion
0x08       8  MetadataDirectory { RVA:u32, Size:u32 }
0x10       4  Flags
0x14       4  EntryPointToken or native RVA
0x18       8  ResourcesDirectory { RVA:u32, Size:u32 }
...            remaining CLR data directories
```

The parser uses `PEReader` and `MetadataReader`. It never loads the target assembly into the host AppDomain. Every caller-owned stream remains open and returns to its original position.

### ManifestResource records

An embedded CLR `ManifestResource` row has a nil `Implementation` handle. Its `Offset` is relative to the start of `IMAGE_COR20_HEADER.ResourcesDirectory`, where a four-byte record length precedes the resource data.

```text
CLR managed resource blob
Offset                       Size  Field
---------------------------  ----  -----------------------------------
ResourcesDirectory + Offset     4  ResourceLength:u32 LE
+ 0x04                    length  ResourceData[ResourceLength]
```

The parser maps the resource-directory RVA, validates the outer row against the physical stream, and uses the row's declared length to bound the nested ResourceManager stream.

### `.resources` v1 and v2 layout

All offsets below are relative to the beginning of the nested `.resources` stream. Integer fields are little-endian. Strings in the manager/type headers are BinaryReader strings with a 7-bit encoded UTF-8 byte length; resource names are stored as a 7-bit encoded UTF-16LE byte length followed by UTF-16LE bytes.

```text
Offset  Size                         Field
------  ---------------------------  ------------------------------------------
0x00       4                         Magic:u32 = 0xBEEFCACE
0x04       4                         ResourceManagerHeaderVersion:i32
0x08       4                         BytesToSkip:i32
0x0C       BytesToSkip               reader/set type metadata, skipped bounded
...        4                         RuntimeVersion:i32 = 2
...        4                         ResourceCount:i32
...        4                         TypeCount:i32
...        variable                  user type names
...        0..7                      padding to 8-byte relative alignment
...        ResourceCount * 4         name hashes:i32 (unused during enumeration)
...        ResourceCount * 4         name positions:i32
...        4                         DataSectionOffset:i32, stream-relative
...        variable                  name section
...        variable                  data section
```

Each name position is relative to the start of the name section. The following signed data position is relative to the data section.

```text
Name record
+-------------------------------+
| NameByteLength: 7-bit int     |
+-------------------------------+
| UTF-16LE name bytes           |
+-------------------------------+
| DataPosition: i32 LE          | -> data section
+-------------------------------+

Data record for Stream/ByteArray
+-------------------------------+
| TypeCode: 7-bit int           | 32 = ByteArray, 33 = Stream
+-------------------------------+
| Length: i32 LE                |
+-------------------------------+
| Data[Length]                  |
+-------------------------------+
```

MicaSetup's official artifacts store `resources/setups/publish.7z` and `resources/setups/uninst.exe` as v2 `ResourceTypeCode.Stream` values. Dumplings returns absolute physical file offsets that start at the stream data and exclude both the type code and length prefix. Runtime version 1 uses an index into the preceding type-name table in place of a `ResourceTypeCode`. The parser maps its primitive framework types but leaves custom serialized records opaque. Supported primitive records are decoded without invoking `BinaryFormatter` or constructing custom resource types. User-defined resource types retain their declared type name as unsupported metadata and are never deserialized.
