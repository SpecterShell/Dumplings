# Redirects, wrappers, providers, and browser sources

See the [task example index](../example-index.md) for current implementations of these patterns.

## Redirected installer URLs

Use [the shared redirect helpers](../../../use-dumplings-functions/references/networking.md#get-redirectedurls). For a GET-only endpoint whose version is in the final target, read the redirect chain without fetching the installer body:

```powershell
$InstallerUrl = Get-RedirectedUrls -Uri $DownloadEndpoint -Method GET | Select-Object -Last 1
$Context.CurrentState.Installer += [ordered]@{ InstallerUrl = $InstallerUrl }
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value
```

Reject an empty version and verify that the resolved host remains official. `Get-RedirectedUrl` issues HEAD and cannot accept a second `-Method` argument. `360.360Ent` needs the first version-bearing GET hop and uses `Get-RedirectedUrl1st` in place of the final-target example above. `Xmind.Xmind` compares x64 and ARM64 versions before replacement. `Anthropic.Claude` uses separate endpoints for artifact types and architectures.

## Custom EXE wrappers with nested MSI

Use this fallback when a proprietary or custom EXE wrapper is not supported by a Dumplings installer plugin and the nested MSI contains the authoritative version or ARP identity. First run the installer analyzer and the applicable family parser. Do not use 7z when Dumplings already has a source-backed extractor for that outer format. This narrow task-side fallback does not permit reusable installer parsers, bridges, analyzers, tests, or CI parser paths to depend on 7-Zip, NanaZip, or another external parser executable.

Follow [wrapper resolution](../../../analyze-winget-installer/references/workflows/wrapper-installers.md#resolve-the-execution-chain). Select the exact nested file the launcher uses. The first `*.msi` match may be a prerequisite, language pack, or different architecture.

### 7-Zip parser-mode examples

Use quoted `'-t#'` only after ordinary listing or the installer analyzer shows that the proprietary wrapper needs 7-Zip's parser view. Parser mode scans for embedded supported streams and can expose positional names such as `2.msi`, `3.msp`, or `2.wrapper_jre_offline.exe`. Always list the exact current artifact first because these names can change between releases:

```powershell
7z.exe l -ba -slt '-t#' $OuterPath | Out-Host
```

`DuoSecurity.Duo2FAAuthenticationforWindows` demonstrates multiple architecture-specific MSI streams, and the Foxit tasks demonstrate an MSI plus an optional MSP:

```powershell
7z.exe e -aoa -ba -bd -y '-t#' -o"${ExtractedPath}" $OuterPath '2.msi' '3.msi' '4.msi' | Out-Host
7z.exe e -aoa -ba -bd -y '-t#' -o"${ExtractedPath}" $OuterPath '2.msi' '3.msp' | Out-Host
```

The Altova tasks extract a CAB through parser mode and then open the CAB with ordinary archive detection. `Oracle.JavaRuntimeEnvironment` performs two parser passes through an embedded EXE before reaching the MSI:

```powershell
7z.exe e -aoa -ba -bd -y '-t#' -o"${OuterDirectory}" $OuterPath '*.cab' | Out-Host
7z.exe e -aoa -ba -bd -y -o"${CabDirectory}" $CabPath '*.msi' | Out-Host
7z.exe e -aoa -ba -bd -y '-t#' -o"${OuterDirectory}" $OuterPath '2.wrapper_jre_offline.exe' | Out-Host
7z.exe e -aoa -ba -bd -y '-t#' -o"${InnerDirectory}" $NestedExePath '2.msi' | Out-Host
```

Check `$LASTEXITCODE` and each expected path after every command. Parse each MSI once with `Get-MsiInstallerInfo`, verify its `PackageArchitecture`, ProductCode, and UpgradeCode, and do not map architecture from parser-stream order alone. See the installer-analysis [7-Zip diagnostics](../../../analyze-winget-installer/references/workflows/installer-analysis.md#2-run-static-analysis) for the parser boundary and safety rules.

For one named MSI payload, keep the outer installer in PackageTask's cache and parse the extracted database once:

```powershell
$Installer = $Context.CurrentState.Installer[0]
$Url = $Installer.InstallerUrl
$Context.InstallerFiles[$Url] = $OuterPath = Get-TempFile -Uri $Url
$ExtractedPath = New-TempFolder

try {
  & 7z.exe e -aoa -ba -bd -y "-o$ExtractedPath" $OuterPath 'ProductSetup.msi' | Out-Host
  if ($LASTEXITCODE -ne 0) {
    throw "7z failed to extract ProductSetup.msi with exit code $LASTEXITCODE."
  }

  $MsiPath = Join-Path $ExtractedPath 'ProductSetup.msi'
  if (-not (Test-Path -LiteralPath $MsiPath -PathType Leaf)) {
    throw 'The expected nested MSI was not extracted.'
  }

  Import-DumplingsPlugin 'Installer.MSI'
  $MsiInfo = Get-MsiInstallerInfo -Path $MsiPath
  $Context.CurrentState.RealVersion = $MsiInfo.DisplayVersion

  # Write parser-owned fields only when the unsupported outer wrapper prevents manifest generation from reaching the MSI and the reference manifest needs those values refreshed.
  $Installer.ProductCode = $MsiInfo.ProductCode
  $Installer.AppsAndFeaturesEntries = @(
    [ordered]@{
      UpgradeCode   = $MsiInfo.UpgradeCode
      InstallerType = $MsiInfo.InstallerType
    }
  )
} finally {
  Remove-Item -LiteralPath $ExtractedPath -Recurse -Force -ErrorAction SilentlyContinue
}
```

Reuse the aggregate [MSI result](../../../analyze-winget-installer/references/families/msi-wix/workflow.md) so you do not invoke separate readers. The sample's ARP overrides apply only when the selected MSI owns the visible entry. If it is hidden or a wrapper writes a different key, follow [Apps & Features authoring](../../../author-winget-manifest/references/manifest/apps-and-features.md) for the visible owner. Omit explicit fields that normal outer analysis can refresh.

Extraction rules:

- Check `$LASTEXITCODE` and the expected file after every 7z invocation.
- Use `e` only when flattening one exact file is safe. Use `x` when preserving nested paths avoids collisions or proves which payload was selected.
- Use `-t#` only for a verified raw-section layout where 7z exposes numbered streams such as `2.msi`. Verify their MSI identities on each version.
- When several MSIs exist, map each exact payload to its WinGet architecture and compare `PackageArchitecture` with that mapping. Do not infer architecture from extraction order.
- For a nested EXE chain, make a separate bounded extraction directory for each layer and validate every intermediate file before continuing.
- Pass an extracted MSP through `Get-MsiInstallerInfo -PatchPath` when the patch changes the effective ProductVersion or ProductCode represented by the wrapper.
- Remove temporary extraction directories in `finally`. Leave the outer file registered in `$Context.InstallerFiles` for PackageTask to clean up.
- Keep 7z in task-specific discovery only. Installer parsers and CI-critical static analysis must not invoke or depend on 7-Zip, NanaZip, or another external parser executable.

Open these concrete tasks according to the wrapper layout being analyzed. Their archive paths are useful evidence, but several retain legacy individual readers or manual manifest mutation and should not be copied line for line:

| Wrapper layout | Task examples |
| --- | --- |
| One named MSI | `ALTEC.DataPrint`, `Cisco.WebexWRFtoWMV`, `Cjwdev.ADInfo.Free`, `Texthelp.Equatio` |
| Architecture-specific MSI payloads | `Apple.iTunes`, `dotPDN.PaintDotNet`, `Plenom.kuandoHUB`, `Plenom.kuandoBusylight.Webex` |
| Numbered raw-section MSI streams | `Maximus5.ConEmu`, `DuoSecurity.Duo2FAAuthenticationforWindows`, `Google.EarthPro`, `UCBerkeley.BOINC` |
| Nested EXE followed by MSI | `Siemens.JT2Go`, `Oracle.JavaRuntimeEnvironment`, `PTC.CreoView.Express` |
| Cabinet followed by MSI | `Altova.Authentic.Enterprise`, `Altova.DatabaseSpy.Enterprise`, `Altova.XMLSpy.Professional` |
| MSI with an optional MSP projection | `Foxit.FoxitReader`, `Foxit.PhantomPDF`, `Foxit.PhantomPDF.Subscription.MSI` |

## Shared provider tasks

Use the [shared vendor data pattern](../task/dependencies-and-providers.md#share-vendor-data-explicitly) when at least three tasks would otherwise fetch the same response. `#Argente` fetches x86, x64, and ARM64 catalogs. Consumers select their own product rows and check that the selected variants agree on version.

`#JetBrains` demonstrates batching many product codes by channel and storing one catalog under `$Global:DumplingsStorage.JetBrainsApps`. Individual `JetBrains.*` tasks select one product/channel and add checksum data and architecture-specific URLs. Do not manually set parser-readable ProductCode or Apps & Features values in new consumers unless current static analysis cannot resolve them.

## Browser-only sources

Use the [scoped browser helper](../../../use-dumplings-functions/references/browser.md#use-playwrightpage) only after ordinary HTTP, source inspection, and official APIs fail; declare `Import-DumplingsPlugin 'Browser.Playwright'` before calling it in a task script. `BLife.CustomCursor` returns a detached value from its lease. Keep browser objects in the lease and do installer parsing or release-note formatting after it ends.
