# Burn parser internals

This reference supports parser implementation and review. For installer analysis and manifest authoring, use the [Burn workflow](../../families/burn/workflow.md).

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

The Burn reader accepts version-2 `.wixburn` headers with CAB containers. Full inspection reads the UX manifest and optional bootstrapper application data. The selected-MSI partial operation reads one authored attached payload through the managed CAB reader.

## Binary structure

Burn stores a fixed bundle header in the PE section named `.wixburn`. The first container is the UX CAB at `StubSize`. Attached payload CABs begin at WiX's calculated engine boundary, after the UX data and any preserved original engine signature. A separately applied current Authenticode signature can follow the attached containers.

```text
PE bundle stub
+-- .wixburn section                bundle registration/header record
+-- UX CAB at StubSize              contains entry "0" (BurnManifest XML)
+-- optional original signature     included in EngineSize
+-- attached container 1            begins at EngineSize
+-- attached container N            follows the previous declared range
`-- optional current signature      PE certificate table after payloads
```

```text
Base       Offset  Size       Field
---------  ------  ---------  ----------------------------------------
[section]  0x00    4          Magic 0x00F14300, uint32 LE
[section]  0x04    4          Format version (supported: 2), uint32 LE
[section]  0x08    16         Bundle GUID, Windows GUID byte order
[section]  0x18    4          StubSize, uint32 LE -> [abs]
[section]  0x1C    4          OriginalChecksum, uint32 LE
[section]  0x20    4          OriginalSignatureOffset, uint32 LE
[section]  0x24    4          OriginalSignatureSize, uint32 LE
[section]  0x28    4          ContainerFormat (1 = CAB), uint32 LE
[section]  0x2C    4          ContainerCount, uint32 LE
[section]  0x30    4*N        Container sizes, uint32 LE
```

Container sizes frame exact sequential ranges. `AttachedIndex` maps physical attached slots to authored container IDs. Manifest XML describes logical payload paths, chain order, package conditions, cache IDs, install arguments, scope variables, and ARP registration. Physical adjacency does not by itself identify the visible ARP owner.

`Expand-BurnInstaller` projects the embedded bytes using the WiX 7 extraction model:

```text
<Destination>\
+-- UX\
|   +-- manifest.xml
|   `-- <UX Payload.FilePath>
+-- WixAttachedContainer\
|   `-- <Payload.FilePath>
`-- <CustomContainerId>\
    `-- <Payload.FilePath>
```

Entry `0` becomes `UX\manifest.xml`. Opaque `u*` and `a*` source names are replaced with their manifest `FilePath` values. Unmapped CAB records retain their authored CAB paths under the corresponding directory. External payloads and detached containers are reported but never downloaded. WiX 7 provides this behavior through `wix burn extract`. `dark -x` is the older WiX 3 command.

## Detection invariants

`Test-BurnBundle` requires the PE and `.wixburn` layout to parse and a nonempty declared UX range. This probe checks the framing without decoding entry `0` or proving that the manifest and attached cabinet agree.

## Metadata projection

`Get-BurnInfo` reports bundle registration separately from chained package evidence. Package architecture and scope projections use authored evidence and do not prove which conditions will hold on the target. A selected partial MSI result belongs to that payload (and is separate from the outer bundle's ARP entry).

## Bounds and malformed input

`Get-BurnPartialMsiInfo` takes an exact manifest `ContainerId` and root `PayloadId`, plus an injected `ReadMsi` callback. It reads UX entry `0`, validates the authored container relationship and selects one exact CAB source entry. Physical offsets describe the enclosing cabinet. A member's decoded folder offset is never presented as an offset in the executable. Detached and external payloads return unsupported evidence without acquisition.

The selected MSI requires explicit `MaximumSpoolBytes` permission. Defaults are 64 MiB of outer logical reads, 4 MiB for the UX manifest, 128 MiB of decoded bytes per cabinet (including skipped prefix blocks), and 8 MiB of MSI reads. The member stream deletes its spool on disposal. The command closes an owned source and restores the position of a borrowed source without closing it. A complete result contains `Metadata.Msi`; incomplete results keep selection and read costs where available, but no metadata. The callback must return one atomic result with Boolean claims `EvidenceOnly: true`, `WholeFileVerified: false` and `TransformsApplied: false`.

## Performance considerations

The partial path uses a bounded view of each needed CAB and stages only decoded members. In contrast, `Expand-BurnInstaller` copies embedded CAB ranges to temporary files before cataloging them, even with a name selector. The path-based Toolkit CAB helpers try the managed reader first and can use Windows DTF CAB support on an unsupported codec. The extraction stage is removed when the operation ends.

## Known gaps

The partial wrapper path supports stored and MSZIP data in a single cabinet. LZX, Quantum and linked sets remain unsupported even on Windows. It does not use the path-based native fallback or attempt a whole-file download. The `burn` family registers `InspectPartial` with field `Msi`, but selection and spooling still require caller input. Completion does not verify the bundle hash, signature or installed state.

## Implementation mapping

`Modules/Dumplings.Plugins/Plugins/Installer.Burn/Installer.Burn.psd1` points to the probe and operation exports in `Libraries/Installers/BurnNative.psm1`, which imports the parser in `Burn.psm1`. The path and stream CAB routes are separate functions in `Installer.Toolkit/Libraries/Infrastructure/Cabinet.psm1`.

## Representative fixtures

`BurnPartialMsi.Tests.ps1` exercises stored and MSZIP records, exact selection and malformed or incomplete callbacks. Its optional Windows cases compare a pinned Python 3.14.6 MSZIP payload with full extraction, and reject the original Grammarly 6.8.263 LZX UX cabinet before testing a controlled stored repack. The repack does not demonstrate LZX partial support. `WinGetPartialWrappers.Tests.ps1` covers registry and cold-HTTP integration with cached fixtures.

## Source references

- [WiX Burn common header and engine-boundary reader](https://github.com/wixtoolset/wix/blob/main/src/wix/WixToolset.Core.Burn/Bundles/BurnCommon.cs)
- [WiX Burn UX and attached-container extraction](https://github.com/wixtoolset/wix/blob/main/src/wix/WixToolset.Core.Burn/Bundles/BurnReader.cs)
- [WiX 7 `wix burn extract` command](https://github.com/wixtoolset/wix/blob/main/src/wix/WixToolset.Core.Burn/CommandLine/ExtractSubcommand.cs)
