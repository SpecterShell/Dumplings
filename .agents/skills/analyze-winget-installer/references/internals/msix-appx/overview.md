# MSIX and AppX parser internals

This reference supports parser implementation and review. For installer analysis and manifest authoring, use the [MSIX and AppX workflow](../../families/msix-appx/workflow.md).

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

The `msix` family inspects AppX and MSIX packages and bundles. The registry's `InspectPartial` reads only outer metadata. A separate command, `Get-MSIXBundlePackagePartialInfo`, reads one stored application package selected by its authored architecture.

## Binary structure

AppX/MSIX packages are ZIP-based Open Packaging Convention containers. The package manifest defines identity and dependencies. The block map hashes payload blocks; `AppxSignature.p7x` carries the package signature. Bundles contain a bundle manifest plus nested package files.

```text
ZIP/OPC package
+-- [Content_Types].xml
+-- AppxManifest.xml                identity, architecture, capabilities
+-- AppxBlockMap.xml                per-file block hashes
+-- AppxSignature.p7x               PKCS #7 signature
`-- application payload files

ZIP/OPC bundle
+-- AppxMetadata/AppxBundleManifest.xml
+-- AppxBlockMap.xml / AppxSignature.p7x
`-- nested *.appx / *.msix packages selected by architecture/resource
```

The ZIP central directory supplies entry ranges. The probe identifies package versus bundle from the manifest path, while AppX versus MSIX type evidence can also use extensions, HTTP content type, or declared bundle payload names. `SignatureSha256` is the hash of the `AppxSignature.p7x` entry. The MSIX parser does not verify publisher trust, block-map integrity or the whole installer. `Get-AppInstallerInfo` reads XML update metadata pointing to packages or bundles; an `.appinstaller` document does not match the package probe.

## Detection invariants

`Test-MSIXInstaller` requires exactly one of the package and bundle manifest paths plus `[Content_Types].xml` and `AppxBlockMap.xml`. It requires the expected XML root and namespace and an identity with a nonempty name and publisher and a four-part numeric version. The probe does not require a signature part or use the outer filename extension to accept a package.

## Metadata projection

Full inspection projects the package family name, identity and manifest declarations such as platforms, dependencies, associations and capabilities. It leaves `ProductCode` null without falling back to a registry uninstall key. Outer partial inspection returns the selected `Manifest`, `PackageKind` and/or `SignatureSha256` under `Metadata`. An absent requested signature part yields a null hash. The selected bundle-package reader returns `BundleIdentity`, `PackageManifest` and, if requested, `PackageSignaturePartSha256` for the inner package only.

## Bounds and malformed input

The partial readers accept a local path or a borrowed seekable range. They default to 8 MiB of logical source reads and 4 MiB per expanded metadata entry. Bundle selection adds a 4 MiB default logical budget within the chosen member. It requires one unambiguous application row for the exact architecture, cross-checks the authored file name, offset and size against a stored ZIP member, and compares the package identity with the bundle declaration. Incomplete reads return no metadata. Owned sources are closed; borrowed sources are left open and their position is restored.

## Performance considerations

`Get-MSIXPartialInfo` does not open bundle application payloads. `Get-MSIXBundlePackagePartialInfo` opens only the declared application member, without decoding its siblings. `Get-MSIXTopLevelInfo -Uri` instead uses `New-WinGetHttpRangeStream` when available, closes that transport, and does not fall back to a full download. Transport limits are separate from logical reads.

## Known gaps

The selected-package command does not select resources, infer emulation or fall back to a neutral application. Compressed application members are unsupported by that command. Its metadata and signature-part hash do not prove that Windows will install the selected package.

## Implementation mapping

`Modules/Dumplings.Plugins/Plugins/Installer.MSIX/Installer.MSIX.psd1` maps the `msix` family probe, full inspection and outer partial operation to `Libraries/Installers/MSIX.psm1`. The selected-package command uses the stored-member reader in `Installer.Toolkit/Libraries/Infrastructure/Zip.psm1`. The top-level metadata stream is implemented in `Installer.MSIX/Source/Managed/MSIX/MetadataReadStream.cs`.

## Representative fixtures

`MSIX.Partial.Tests.ps1` asserts local and loopback outer reads, atomic failure and stream ownership. `MSIX.BundlePartial.Tests.ps1` checks stored-member selection and rejection of ambiguous or mismatched declarations. Its optional pinned NanaZip cases cover x64 and arm64 stored application members in a bundle with a ZIP64 footer, without reading the sibling payload interior. `MSIX.HttpRange.Tests.ps1` checks transport disposal and refusal to fall back when a server ignores Range.

## Source references

- [MSIX Packaging](https://github.com/microsoft/msix-packaging)
