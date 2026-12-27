param($Context)

$ReadInstallerInfo = {
  param([string]$Path)
  $InstallerFileExtracted = New-TempFolder
  try {
    7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Path '*.exe' | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted '*.exe' | Get-Item -Force | Select-Object -First 1
    $Version = $InstallerFile2 | Read-ProductVersionFromExe
    [ordered]@{
      Version              = $Version
      ProductCode          = "Crucial Storage Executive $Version"
      NestedInstallerFiles = @(
        [ordered]@{
          RelativeFilePath = [System.IO.Path]::GetRelativePath($InstallerFileExtracted, $InstallerFile2.FullName)
        }
      )
    }
  } finally {
    Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
  }
}

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.crucial.com/support/storage-executive.html'
  Read-PlaywrightPageContent -Page $Page
} | Get-EmbeddedLinks

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Where({ try { $_.href.EndsWith('.zip') } catch {} }, 'First')[0].href
}

$ExtractedInfoByPath = @{}
$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = {
    param($Path)
    $Info = & $ReadInstallerInfo $Path
    $ExtractedInfoByPath[$Path] = $Info
    return $Info.Version
  }.GetNewClosure()
}
if ($Result.NeedsMetadata -and $Result.Artifacts[0].Path) {
  $ArtifactPath = $Result.Artifacts[0].Path
  $Info = if ($ExtractedInfoByPath.ContainsKey($ArtifactPath)) { $ExtractedInfoByPath[$ArtifactPath] } else { & $ReadInstallerInfo $ArtifactPath }
  # ProductCode
  $Result.CandidateState.Installer[0]['ProductCode'] = $Info.ProductCode
  # NestedInstallerFiles
  $Result.CandidateState.Installer[0]['NestedInstallerFiles'] = $Info.NestedInstallerFiles
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
