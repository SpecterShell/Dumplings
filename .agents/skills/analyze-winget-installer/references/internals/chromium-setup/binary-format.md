# Chromium Setup formats

See the [family overview](overview.md) for supported formats and source references.

## Binary structure

### Mini-installer

#### Binary structure

The mini-installer stores the setup executable and product archive in PE resources. Resource names and IDs are resource-relative.

```text
Chromium mini-installer PE
+-- B7 setup*.7z                   preferred compressed setup resource
+-- BL setup.ex_                   compressed setup fallback
+-- BN setup.exe                   uncompressed setup fallback
`-- B7/BN product archive          chrome.7z or vendor equivalent
```

Current setup executables also expose a contiguous `kInstallModes` array. PE32+ records are 232 bytes. PE32 records are 168 bytes.

```text
InstallConstants configuration prefix (PE32+; PE32 uses 4-byte pointers)
Offset  Size  Field
------  ----  -----------------------------------------------
0x00       8  sizeof(InstallConstants), size_t = 232
0x08       4  mode index; primary mode must be 0
0x0C       4  alignment padding
0x10       8  -> install_switch, ASCII
0x18       8  -> install_suffix, UTF-16LE
0x20       8  -> logo_suffix, UTF-16LE
0x28       8  -> updater app_guid, UTF-16LE
0x30       8  -> base_app_name, UTF-16LE
0x38       8  -> base_app_id, UTF-16LE
0x40       8  -> browser ProgID prefix, UTF-16LE
0x48       8  -> browser description, UTF-16LE
0x50       8  -> direct-launch URL scheme, ASCII
...           remaining GUID, channel, icon, and sandbox fields
0xE8          next contiguous mode record
```

#### Parsing behavior

Apply the source-defined setup precedence `B7`, then `BL`, then `BN`. Decode only the selected setup resource, then parse linked `InstallConstants` records through mapped PE pointers.

#### Metadata projection

Use validated install modes for channel selectors and system-level support. Report the product archive and selected setup resource separately so nested execution remains distinct from physical adjacency. Do not combine application GUIDs, names, suffixes, ProgIDs, protocols, updater paths, or registry literals into `ProductCode`.

#### Limits and gaps

Every pointer must resolve through a mapped PE section, strings must satisfy their field encoding, and mode indexes must be contiguous. The reader checks at most 512 aligned size-pattern candidates and 32 modes per array. Equally complete arrays with different signatures produce a diagnostic and no selected mode table; they do not reject an otherwise valid outer installer. Vendor forks without a compatible configuration layout retain unresolved mode evidence.

### Chromium Updater

#### Binary structure

```text
Chromium Updater PE
+-- B7 updater.packed.7z
|   `-- updater.7z
|       +-- bin/updater.exe
|       `-- bin/Offline/{bundle-guid}
|           +-- OfflineManifest.gup or {app-id}.gup
|           `-- {app-id}/target installer
`-- certificate table              optional framed updater tag
```

The source-defined certificate tag uses bounded UTF-16LE start and end markers, `Gact2.0Omaha` and `ahamO0.2tcaG`. Microsoft Edge uses the bounded `MSEDGE_` and `_EGDESM` framing.

#### Parsing behavior

Open the `B7` resource named `updater.packed.7z`, select `updater.7z`, and inspect the bounded offline bundle. Match the tag's application identity to the corresponding offline manifest before selecting the configured target installer.

The reader also accepts the source-compatible `updater.7z` resource name. Target selection ranks the manifest's install action before package names, accepts a literal name or its appended application-ID suffix, and checks a declared size. A renamed target can be considered through a unique size match only when the package declares SHA-256; exported bytes must pass that hash before nested inspection. Multiple matching manifests or equally ranked targets remain errors or incomplete nested evidence (never an arbitrary first-EXE choice).

#### Metadata projection

Treat the updater `appguid` as update-protocol identity, never as the target application's ARP `ProductCode`. Project target version and executed payload only after the matching offline manifest and installer validate. Leave ProductCode unresolved even when a nested target is available.

#### Limits and gaps

Tagged online bootstrappers do not contain authoritative target metadata. Return no target version when the matching offline bundle is absent. ProductCode is always unresolved. Bound certificate-table reads, nested archive sizes, manifest selection, and extracted payload paths.

### Google Updater

#### Binary structure

Current Google Updater packages use the [Chromium Updater](#chromium-updater) packed-resource, offline-bundle, and certificate-tag layout. Older Google Update packages use the [Omaha](#omaha) metainstaller layout.

#### Parsing behavior

Classify the container before interpreting updater metadata. For the current format, match the protocol application identity to its offline manifest and configured target installer. Route legacy resource ID `102` payloads through the Omaha decoder.

#### Metadata projection

Keep updater identity and version separate from the target application's version and visible ARP entry. The parser does not project ProductCode from Google Updater, its application identity, or its target payload.

#### Limits and gaps

An online bootstrapper may expose only updater metadata. Preserve existing target fields and emit unresolved evidence when no bounded offline target package is available.

### Omaha

#### Binary structure

```text
Omaha metainstaller PE
+-- B resource ID 102
|   `-- LZMA -> BCJ2 -> TAR
|       +-- offline manifest
|       `-- configured EXE payload
`-- certificate table              optional Omaha tag
```

```text
Omaha UTF-8 tag in certificate table
Offset  Size       Field
------  ---------  --------------------------------
0x00    12         ASCII "Gact2.0Omaha"
0x0C    2          TagLength, uint16 BE
0x0E    TagLength  query string, UTF-8
```

#### Parsing behavior

Read only resource ID `102`, decode the bounded LZMA and BCJ2 streams, then enumerate the TAR catalog. Select the executable configured by the decoded package metadata without scanning the entire installer for an arbitrary EXE.

#### Metadata projection

The certificate tag identifies the updater application and request parameters. It is not ARP ProductCode evidence. Analyze the selected nested executable for target version and switch behavior, but leave ProductCode unresolved.

#### Limits and gaps

Validate resource bounds, tag length, decompressed sizes, BCJ2 ranges, TAR entries, and safe output paths. Online Omaha packages without a target payload require network or VM evidence and must not project the outer updater version as the target version.

Omaha decoding uses owned temporary files for LZMA output, BCJ2 parts, and TAR data. The BCJ2 container has a 20-byte header containing the TAR length and four part lengths; all parts must consume the decoded input exactly. Both decoder stages must match their declared output and end without extra decoded bytes. Closing the context removes its temporary tree.
