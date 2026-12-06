# HTTP range reads

Use `Get-MSIXTopLevelInfo -Uri $InstallerUrl` for an MSIX package or bundle's outer manifest and signature-entry hash. For a base MSI, open a range stream and read the Property table:

```powershell
$stream = New-WinGetHttpRangeStream -Uri $InstallerUrl
try { Get-MsiPartialInfo -Stream $stream } finally { $stream.Dispose() }
```

For an MSI inside a ZIP, use `Get-MsiZipPartialInfo -Stream $stream -RelativeFilePath 'sub/setup.msi'`. Stored members support direct reads. Deflated members require an explicit `-MaximumSpoolBytes` budget. The member path must match one entry.

These commands do not populate the installer cache or verify its SHA-256, signature or installability. Unsupported media and exhausted budgets are not a reason to substitute partial output for verified metadata. Use a complete download when the caller requires one. See the [transport contract](../../../Modules/Dumplings.Plugins/Plugins/WinGet.Download/README.md) for limits and failure conditions.

## Comparison with local files

Use the [parity harness](Parity.md) to repeat the full-file and range comparisons with cached fixtures and a loopback HTTP server.

The following publisher URLs matched their complete local fixtures using the default range budgets. MSIX checks compared the outer manifest XML and signature-part hash. MSI checks compared selected base Property values. The counter excludes HTTP headers, redirects' bodies and TLS overhead.

| Fixture | HTTP body bytes read | Complete file bytes |
| --- | ---: | ---: |
| Lamina 11.28000.16.0 x64 | 179,300 | 92,322,915 |
| NanaZip 7.0.1882.0 bundle | 37,848 | 12,293,079 |
| ScreenToGif 2.43.2 x64 | 282,625 | 7,426,048 |
| Box Drive 2.51.234 | 1,638,401 | 71,190,016 |

The [MSI tests](../../../Modules/Dumplings.Plugins/Tests/Installers/MSIPartial.Tests.ps1) also check the values against the Windows Installer API. The [embedded MSI tests](../../../Modules/Dumplings.Plugins/Tests/Installers/EmbeddedMsiPartial.Tests.ps1) compare the x86 and x64 selections from Cjwdev's bootstrapper with full extraction.

## Earlier publisher replay

The experiment traces .NET `ZipArchive` reads for the top-level package or bundle manifest and, when present, `AppxSignature.p7x`. It verifies the local fixture against its sidecar first, rounds the reads to 64 KiB pages, and coalesces adjacent pages. Pass `-Replay` to request those ranges from the publisher and compare every returned byte with the pinned file. Without that switch the test stays offline.

```powershell
$fixture = Get-ChildItem ../Dumplings-TestFixtures/Installers/MSIX -Recurse -Filter 'Lamina_*.msix' -File | Select-Object -First 1
./Utilities/Testing/http-range/Measure-MSIXRangeRead.ps1 -Path $fixture.FullName -Replay
```

| Asset | File bytes | Response body bytes | Range GETs |
| --- | ---: | ---: | ---: |
| Lamina 11.28000.16.0 x64 | 92,322,915 | 179,299 | 2 |
| NanaZip 7.0.1882.0 bundle | 12,293,079 | 37,847 | 1 |
| Desktop App Installer 1.29.380 release bundle | 217,276,577 | 24,737 | 1 |
| VCLibs x86 14 desktop | 6,067,364 | 38,052 | 1 |
| Windows Terminal 1.25.3131.0 bundle | 23,807,268 | 17,700 | 1 |
| XML Notepad 2.9.0.17 bundle | 3,833,290 | 32,202 | 1 |

All six HTTPS replays matched: 329,837 response-body bytes for 355,600,493 bytes of packages. The byte counts exclude redirects, headers and TLS. The replay knows the page addresses from the local trace. A cold online ZIP reader would have to discover the directory and entry offsets as it goes, so these request counts are optimistic. This measures top-level metadata only. Full MSIX analysis may also open architecture-specific packages inside a bundle. A compressed nested package or a solid install4j payload can require much more input. Don't apply the table to those operations.
