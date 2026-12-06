# Setup Factory metadata model

See the [family overview](overview.md) for supported formats and source references.

## Metadata projection

### Installed-file tables

The outer catalog is a bootstrap catalog; it is not the installed application file list. The decompressed `irsetup.dat` contains one generation-specific class table whose records describe installed destinations and the payload streams appended after the outer records. The common class header is:

```text
Offset  Size  Field
------  ----  --------------------------------------------------------
0x00       2  RecordCount, uint16
0x02       2  Sentinel, 0xFFFF
0x04       2  Class subtype
0x06       2  ClassNameLength, uint16
0x08       *  ClassName bytes: CFileInfo or CSetupFileData
next       *  generation-specific records
```

Setup Factory 4 uses `CFileInfo` records beginning with the physical packed size and CRC, followed by a variable-length source path, split local timestamp, file-comparison values, destination, overwrite policy, shortcut settings, registration policy, and schema-dependent condition fields. Setup Factory 5 and 6 move the source and destination strings before the sizes and use one-byte strings. Version 5 separates records with a two-byte marker; version 6 stores that marker as part of each record.

```text
Setup Factory 4 CFileInfo
+0x00       4  PackedSize, uint32
+0x04       4  Expanded CRC32, uint32
+0x08       *  SourcePath, variable-length string
next        8  year:uint16, month/day/hour/minute/second/pad:uint8
next       16  four legacy file-comparison words, uint32[4]
next        4  ExpandedSize, uint32
next        1  OriginalAttributes
next        *  DestinationPath
next        1  OverwriteMode: 0 same-or-older, 1 older, 2 always, 3 never, 4 ask
next        1  CreateShortcut
next        *  ShortcutDescription, ShortcutLocation, Arguments, WorkingDirectory
next        4  IconIndex, uint32
next        4  ShortcutHotKey, uint32
next        4  ShortcutWindowMode, uint32
next        *  Components
next        1  RegisterTrueTypeFont
next        *  FontRegistryName
schema 1+   1  RegisterWithDllRegisterServer
schema 1+   1  StoreUncompressed; inverse of IsCompressed
schema 2    1  LegacyOperatingSystemMask; default 0x1F
schema 2    1  UseTrueVersion; read VS_FIXEDFILEINFO when true
schema 2    4  FileVersionMS; expected dwFileVersionMS
schema 2    4  FileVersionLS; expected dwFileVersionLS

Setup Factory 5/6 CFileInfo
+0x00     0|4  version 6 record prefix, absent in version 5
next        *  FullSourcePath, BaseName, SourceDirectory, suffix, RuntimeFolder
next        4  ExpandedSize, uint32
next        1  OriginalAttributes
next       12  creation, access, and modification time, uint32[3]
next        1  UseTrueVersion
next       24  product version, file version, and file date words
next        *  destination, overwrite, backup, protection, shortcut, icon, font, registration, in-use, compression, attributes, removal, shared-file, and condition fields
SF5         4  LegacyOperatingSystemMask, uint32; 0xFFFFFFFF accepts every supported OS
SF5         4  LegacyLanguageCondition, uint32; zero accepts every global language
SF5         *  ANDed LegacyAdvancedConditions, variable-length CConditionData records
SF6         *  runtime condition, install-type selector, and option-value list
tail        4  PackedSize, uint32
tail+4      4  Expanded CRC32, uint32
tail+8      1  StoreOnly
tail+9     32  builder bookkeeping words; word 4 supplies DisableCrcCheck
tail+41     *  four builder-side strings retained only for record alignment
```

The string historically labeled `StorageClass` is the builder's run-time folder. Values such as `Archive\qml\QtQuick` describe a folder inside the run-time archive and do not prove that a record is external or absent. The first source string is the complete source path. The following source-directory string is retained independently and must not be prepended to the complete path.

Version 7 introduces `CSetupFileData`. Its five-byte prefix belongs to every record. Version 8 moves those five bytes to the table header and expands sizes and timestamps to 64 bits. The validated 8.1, 9.0, and 9.1.0 media use ten destination-layout bytes, while 9.1.1, 9.2, and 9.5 use eleven. Version 10.2 adds a separate reserved byte immediately before the compression and attribute flags, and its object grows by the same change set observed in the 10.2.0.0 runtime. The parser selects these layouts by validating the complete table; it does not trust the outer product version.

```text
Setup Factory 7 CSetupFileData
+0x00       4  Schema = 1, uint32
+0x04       1  FieldReference, Boolean
next        *  source path, base name, source directory, suffix, runtime folder, description
next        1  Recurse
next        1  MatchMode
next        4  ExpandedSize, uint32
next        1  OriginalAttributes
next       12  creation, access, and modification time, uint32[3]
next       25  true-version flag and product/file/date comparison words
next        *  DestinationPath
next       10  overwrite, backup, protection, and seven shortcut-location flags
next        *  shortcut location, comment, description, arguments, working directory, and icon path
next        4  IconIndex, uint32
next        1  ShortcutWindowMode
next        2  ShortcutHotKey, uint16
next        *  font and registration policy, attributes, CRC policy, install order, removal policy, conditions, build configurations, package selector, packages, and notes
tail        4  PackedSize, uint32
tail+4      4  Expanded CRC32, uint32
tail+8      1  StoreOnly

Setup Factory 8-10 CSetupFileData table
+0x00       5  table-wide observed prefix
next        *  repeated records

Setup Factory 8-10 record
+0x00       *  source path, base name, source directory, suffix, runtime folder, description
next        1  Recurse
next        1  MatchMode
next        8  ExpandedSize, int64
next        1  OriginalAttributes
next        4  CArchive int64 marker 0x8000000A
next        8  CreationTime, Unix seconds
next        4  CArchive int64 marker 0x8000000A
next        8  AccessTime, Unix seconds
next        4  CArchive int64 marker 0x8000000A
next        8  ModificationTime, Unix seconds
next        1  UseTrueVersion
next       24  product version, file version, and file date words
next        *  DestinationPath
next    10|11  overwrite, backup, protection, seven shortcut-location flags, and optional StartScreenPinning; 11-byte route begins at runtime 9.1.1
next        *  shortcut location, comment, description, arguments, and working directory
next        1  UseExternalIcon
next        *  IconPath
next        4  IconIndex, uint32
next        1  ShortcutWindowMode
next        2  ShortcutHotKey, uint16
SF10        *  AppUserModelID
next        *  font and registration policy, in-use handling, compression, attributes, CRC policy, install order, removal policy, conditions, build configurations, package selector, packages, and notes
tail        8  PackedSize, int64
tail+8      4  Expanded CRC32, uint32
tail+12     1  StoreOnly
```

Each `PayloadCatalog` record has a `Policy` object. `FilePolicySummary` groups entries that can prompt on overwrite, are conditionally installed, self-register code or type libraries, register fonts, suppress in-use notices, remain after uninstall, participate in shared-file accounting, create shortcuts, protect or back up an existing file, skip CRC checking, or are stored without normal installation. These values control installer behavior; they are not padding.

`OverwriteMode: 4` is especially relevant to unattended installation because an existing destination can open a prompt. `SuppressInUseNotice` can defer replacement until restart. `RegisterWithDllRegisterServer` and `RegisterTypeLibrary` make registry effects depend on code in the installed binary. The parser reports these cases with field-scoped diagnostics and does not change manifest fields directly.

Setup Factory 4 schema 0 and 1 file policy is decoded. Schema 2 adds an OS eligibility mask followed by `UseTrueVersion`, `FileVersionMS`, and `FileVersionLS`. Runtime code calls `GetFileVersionInfoSize`, `GetFileVersionInfo`, and `VerQueryValue("\\")` only when `UseTrueVersion` is true, then compares the existing file's `VS_FIXEDFILEINFO.dwFileVersionMS` and `dwFileVersionLS` against those words. Otherwise it uses the serialized file timestamp. The five OS bits represent Windows 3.1 or Win32s, Windows 95, Windows NT 3, Windows NT 4, and `Any OS`; `Any OS` makes the predicate unconditional. The preceding `Components` string is the independent package selector. `LegacyOperatingSystemPolicy` exposes the evaluated targets and ignored bits, while the version fields use the common policy properties.

Setup Factory 5 exposes its 32-bit `LegacyOperatingSystemMask`, `LegacyLanguageCondition`, package selector, and complete ANDed `LegacyAdvancedConditions`. The seven low OS bits correspond to Windows 95, Windows 98, Windows NT 3.51, Windows NT 4, Windows 2000, Windows ME, and Windows XP; higher bits are ignored by the runtime. Zero language accepts every global language, while a nonzero value must equal the runtime language selector. Every advanced condition expands both operands and applies one case-insensitive lexical comparison. Operator values are `0 Equals`, `1 GreaterThan`, `2 LessThan`, `3 GreaterThanOrEqual`, `4 LessThanOrEqual`, and `5 NotEqual`; an unknown value fails that condition. All rows must succeed. These decoded predicates remain scenario-dependent evidence and place the file in `ConditionalEntries`, but they no longer produce an unsupported-encoding diagnostic.

```text
Setup Factory 5 CConditionData
+0x00       *  LeftOperand, one-byte-length CString
next        *  RightOperand, one-byte-length CString
next        4  Operator, uint32; 0 through 5
next        4  Reserved builder/UI value, uint32
next        4  Reserved builder/UI value, uint32
next        *  Reserved builder/UI CString
next        *  Reserved builder/UI CString
```

The two reserved integers and strings are serialized by `CConditionData` but are not read by the runtime evaluator. They remain exact evidence because non-empty strings change record length. The common all-zero case occupies 14 bytes after the operands only because the two empty strings each consume a one-byte zero length; treating that observed size as a fixed suffix desynchronizes records whose builder metadata is non-empty.

### Metadata and system effects

Setup Factory 5 and 6 use the fixed product and built-in uninstall blocks described above. Modern `irsetup.dat` media exposes a bounded `CSessionVar` table. Each record stores a short name and value with generation-specific padding. The parser resolves only names present in the applicable generation, follows nested `%Variable%` references to a depth of 32, and rejects cycles or unknown variables.

`%ProductName%`, `%ProductVer%`, `%CompanyName%`, and `%AppFolder%` provide product metadata when they resolve. For Setup Factory 5 and 6, the enabled built-in uninstall route uses the stored `UniqueRegistryKey` and `ControlPanelDescription`. For modern media, the built-in route is accepted only when the compiled data contains the exact `%ProductName%%ProductVer%` key expression. Literal `Registry.SetValue` calls targeting `Software\Microsoft\Windows\CurrentVersion\Uninstall\<key>` provide more precise ARP evidence and take precedence over built-in defaults.

Registry writes outside the exact uninstall path remain registry or association evidence. They do not prove ARP visibility, ProductCode, or scope. An uninstall entry is visible only when it has a non-empty `DisplayName` and `SystemComponent` is not `1`. HKCU and HKLM entries remain separate, and mixed visible scopes do not collapse into one `Scope` or `ProductCode`.

Legacy and modern registry writes can also establish protocols and file extensions through the shared registry-association projector. Setup Factory 4 and 5 use their generation-specific typed `CRegistryData` records, Setup Factory 6 uses condition-resolved Modify Registry actions, and modern media uses literal Lua calls. The Lua string reader preserves ordinary Windows backslashes while decoding escaped quotes, backslashes, control escapes, and decimal byte escapes. Computed arguments, long-bracket strings, unsupported registry roots, runtime-dependent legacy conditions, external DLL calls, and dynamically assembled paths remain unresolved and produce field-scoped diagnostics. An unresolved call leaves an independently proven built-in ProductCode or scope intact, though additional ARP entries, protocols, and file extensions may remain incomplete.

Setup Factory 7 and earlier commonly stores project text in a Western Windows code page. Text decoding tries strict UTF-8 first and falls back to Windows-1252, which preserves legacy names such as `365dní`.

### Setup runtime

#### Prerequisites and payload placement

Modern media can serialize `CDependencyFile` records before `CSetupFileData`. The record stores a source path twice, expanded and packed 64-bit sizes, a flag, and a build label. Its physical payload precedes the installed application payloads. The parser requires both paths to agree and every size to remain inside the installer before returning a `DependencyPayloads` entry.

```text
CDependencyFile record
+0x00       4  observed fields
next        *  SourcePath, one-byte string
next        8  ExpandedSize, int64
next        8  PackedSize, int64
next        *  repeated SourcePath, one-byte string
next        2  observed flag
next        *  build label, one-byte string
```

Normal media stores each installed-file stream sequentially in record order. The parser assigns offsets until a record no longer fits. If every record fits, `CanExtract` is true. If only a bounded prefix fits, `CanExtractPartial` is true and `SetupFactory.Payload.Truncated` identifies an incomplete or corrupt artifact; prefix records remain forensic evidence and do not form a supported installer route. The first unavailable record terminates offset assignment, and later small records are never packed into leftover bytes speculatively.

Complete Bicom 9.5.3 media verifies the prerequisite framing followed by 750 Communicator or 766 gloCOM application payloads. Earlier short fixture copies ended at valid LZMA prefixes and initially resembled intentionally partial media. Comparing the cached length with the server `Content-Length` established that those files were interrupted downloads. Do not infer web, optional, or component payload behavior from a structurally valid prefix when the declared streams exceed the file boundary.

#### Silent-installation capability and project record

Setup Factory’s unattended behavior has a release boundary. The version 6 builder’s “What’s New in 6.0?” page lists silent installations as a new feature and its command-line reference defines `/S`. The version 5 help has no silent mode, `%SilentMode%`, or silent command-line option. The version 3.1, 4, and 5 routes therefore resolve as interactive-only, while version 6 resolves as supporting `/S` independently of its project default. The version 6 “Run setup in silent mode” setting controls whether the installer starts silently without `/S`. It is not an enable/disable gate for the switch. Startup actions can still assign `%SilentMode%`, including forcing it back to `FALSE`, so action-dependent behavior remains VM evidence when the parsed action flow is not conclusive.

Setup Factory 7 through 10 serialize project-wide unattended-installation settings in `CProjectData`. `EnableSilentMode` is the authoritative artifact-specific gate for the documented `/S` switch; finding `/S` in the runtime proves only that the engine implements the option. The parser first locates the schema and `CreateLog` prefix, then validates the complete `CProjectData` fixed fields, the embedded `CMainWindowSettings` prefix, and the following `CHeadingFont` schema before accepting the Boolean. This structural suffix prevents arbitrary schema-like bytes in Lua or payload data from becoming switch evidence.

```text
CProjectData serialized prefix (irsetup.dat-relative)
+0x00       4  Schema = 1, uint32 LE
+0x04       1  CreateLog, Boolean
next        *  LogFilename, MFC variable-length string
next        1  WriteMode
next        1  ActionDetailLevel
next        1  EnableSilentMode, Boolean; authoritative /S gate
next        1  StartInSilentMode, Boolean
next        1  VerifyArchive, Boolean
next        1  UserProfile, Boolean
next        *  Embedded CMainWindowSettings

CMainWindowSettings validation prefix
+0x00       4  Schema = 1, uint32 LE
+0x04       1  ShowBackground, Boolean
+0x05       4  WindowStyle, uint32 LE
+0x09       4  WindowAppearance, uint32 LE
+0x0D       4  SolidBackColor, uint32 LE
+0x11       4  GradientBackColor, uint32 LE
+0x15       4  GradientForeColor, uint32 LE
next        *  ImageFile, MFC variable-length string
next        1  UseCustomIcon, Boolean
next        *  CustomIcon, MFC variable-length string
next        1  HideTaskbarIcon, Boolean
next        1  AlwaysOnTop, Boolean
next        *  Headline, MFC variable-length string
next        4  CHeadingFont schema = 1, uint32 LE
```

`SupportsSilentInstallation` is tri-state only for malformed or unsupported evidence. Version 3.1, 4, and 5 media return false with `SetupFactory.Installability.SilentUnsupportedByGeneration`; version 6 returns true and `/S`; a validated version 7-10 record returns its compiled `EnableSilentMode` value. Multiple validated modern records resolve by consensus when both silent flags agree. Missing records or conflicting flags return null with `SetupFactory.Installability.SilentSupportUnresolved`. The parser never chooses an arbitrary first or last record.

| Generation | Silent behavior | Parser result |
| --- | --- | --- |
| Setup Factory 3.1 | Predates the silent-installation facility; the 16-bit runtime has no `/S` route | false; interactive-only |
| Setup Factory 4 | Predates the silent-installation facility | false; interactive-only |
| Setup Factory 5 | Predates the silent-installation facility | false; interactive-only |
| Setup Factory 6 | Runtime implements `/S`; startup actions may change `%SilentMode%` | true; `interactive`, `silent` |
| Setup Factory 7-10 | `/S` is gated by compiled `EnableSilentMode` | exact compiled true/false value |

| Fixture | Structural route | `EnableSilentMode` |
| --- | --- | --- |
| Controlled Setup Factory 7 disabled project | `irdat-v7` | false |
| Controlled Setup Factory 7 enabled project | `irdat-v7` | true |
| ReNamer 1.80 | `irdat-v7` | false |
| OutCALL 2.0 | `irdat-v8-plus` | true |
| Setup Factory 8.1 builder media | `irdat-v8-plus` | false |
| Setup Factory 9.0 through 9.5 builder media | `irdat-v8-plus` | true |
| Setup Factory 10.2 builder media | `irdat-v8-plus` | true |

### Uninstaller and ARP

#### Setup Factory 3.1

The verified 3.1 media targets Windows 3.1 Program Manager. `IRDATA.DAT` identifies `IRUNIN31.EXE` as the uninstall runtime and records a program group, but it predates the Windows Add/Remove Programs registry contract. The parser returns no ProductCode, AppsAndFeaturesEntries, registry hive, or scope. It does not manufacture an ARP key from the product name or uninstaller filename.

#### Setup Factory 4

Version 4 starts `irsetup.dat` with embedded `CGeneralData`, `CConclusionData`, and `CUninInfo` members. An enabled built-in uninstall route requires `IncludeUninstall`, a non-empty Control Panel description, and a non-empty unique registry key. That key is ProductCode evidence. A disabled object preserves authored text as configuration evidence but proves no ARP write.

The version 4 project format does not expose the later product version, company, or application-folder variables in the decoded global block. The parser therefore returns only fields established by `CUninInfo` or literal registry operations.

#### Setup Factory 5 and 6

Versions 5 and 6 store product identity and built-in uninstall configuration in fixed project blocks. The uninstall block contains enablement, visibility text, unique key, generated uninstaller name, and supporting wizard text. ProductCode is the exact unique key only when the built-in route is enabled.

Literal `CRegistryData` records in version 5 and condition-resolved Modify Registry actions in version 6 can create additional uninstall entries. A custom entry is visible only when it has a non-empty `DisplayName` and `SystemComponent` is not 1. Custom entries are kept separate from the built-in identity.

#### Setup Factory 7-10

Modern media exposes product variables and uninstall policy in `irsetup.dat`. The built-in route is accepted only when its key expression is the exact compiled `%ProductName%%ProductVer%` form supported by the runtime evidence. Literal Lua registry writes targeting `Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\<key>` provide more precise ARP evidence and take precedence for the fields they establish.

Computed Lua arguments, conditional branches, external DLL results, and dynamically assembled paths remain unresolved. They can indicate that another ARP entry may exist but cannot replace a source-backed key.

#### Hives, views, and visibility

HKCU and HKLM entries remain separate evidence. If visible entries occur in more than one hive, the parser does not collapse them into one scope or ProductCode. The registry view follows the decoded action and runtime profile where available. A PE execution level alone does not prove the uninstall hive.

The common visible-row rule is:

```text
visible = DisplayName is non-empty AND SystemComponent != 1
```

Hidden rows remain installed-state evidence but are not emitted as visible AppsAndFeaturesEntries.

#### Display values and commands

DisplayName, DisplayVersion, Publisher, DisplayIcon, InstallLocation, UninstallString, and QuietUninstallString are returned only when their compiled values resolve deterministically. Product metadata is not copied into an ARP row merely because it looks similar. Generated-uninstaller paths and quoting are retained as evidence. Dynamic arguments or runtime-generated paths require VM validation.

#### Associations

Registry writes outside the exact uninstall path remain registry or association evidence. They do not prove ProductCode or ARP visibility. The shared registry-association projector derives protocols and file extensions from literal, condition-resolved writes. A missing ProgID or computed command produces a structured diagnostic; no association is fabricated.

#### Validation

When package matching depends on ProductCode, scope, registry view, visibility, or uninstall-command quoting, compare the parser tuple against VM installed state. Restore a checkpoint only when the VM is not shared with another task, capture before and after snapshots, record the installer exit code separately, and inspect the exact registry values (do not rely on normalized display text).

### Evidence vocabulary

| Evidence | Establishes | Does not establish |
| --- | --- | --- |
| Structural invariant | Format route, record bounds, payload identity, and extraction | Runtime effects absent from the compiled records |
| Controlled builder comparison | Meaning of a changed project option or field | Compatibility with an untested generation |
| Builder help | Intended switches, variables, and policy | Exact byte placement in every release |
| Runtime inspection | Control flow and decoding behavior for that runtime | Installed state for an arbitrary project |
| VM installed-state comparison | Files, ARP, registry view, scope, and exit behavior for that fixture | A generation-wide rule without corroborating media |

Structural route selection is authoritative. Version resources and embedded runtime identity provide release evidence, but they cannot select a different record reader after the physical format has been validated.
