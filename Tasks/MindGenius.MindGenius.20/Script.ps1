param($Context)

$ExportMindGeniusDownloadPage = Get-DumplingsTaskExport -From '#MindGenius.MindGenius' -Key 'MindGeniusDownloadPage'

$ReadInstallerInfo = {
  param([string]$Path)
  $InstallerFileExtracted = New-TempFolder
  try {
    7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Path 'MindGenius20.msi' | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted 'MindGenius20.msi'
    Import-DumplingsPlugin 'Installer.MSI'
    [ordered]@{
      Version                = $InstallerFile2 | Read-ProductVersionFromMsi
      ProductCode            = $InstallerFile2 | Read-ProductCodeFromMsi
      AppsAndFeaturesEntries = @(
        [ordered]@{
          UpgradeCode   = $InstallerFile2 | Read-UpgradeCodeFromMsi
          InstallerType = 'msi'
        }
      )
    }
  } finally {
    Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
  }
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportMindGeniusDownloadPage.Links.Where({ try { $_.href -match 'MindGenius9\d+\.exe$' } catch {} }, 'First')[0].href
}

$ExtractedInfoByPath = @{}
$TrackingOptions = @{
  Validator                  = 'LastModified'
  SkipOlderLastModified      = $true
  SkipOlderLastModifiedScope = 'AnyUrl'
  ReadVersion                = {
    param($Path)
    $Info = & $ReadInstallerInfo $Path
    $ExtractedInfoByPath[$Path] = $Info
    return $Info.Version
  }.GetNewClosure()
}
if ($Context.LastState -and -not [string]::IsNullOrWhiteSpace([string]$Context.LastState['LastModified'])) {
  $TrackingOptions['LegacyBaseline'] = @(@{ Validator = 'LastModified'; Values = @($Context.LastState['LastModified']) })
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking $TrackingOptions
if ($Result.NeedsMetadata -and $Result.Artifacts[0].Path) {
  $ArtifactPath = $Result.Artifacts[0].Path
  $Info = if ($ExtractedInfoByPath.ContainsKey($ArtifactPath)) { $ExtractedInfoByPath[$ArtifactPath] } else { & $ReadInstallerInfo $ArtifactPath }
  # ProductCode
  $Result.CandidateState.Installer[0]['ProductCode'] = $Info.ProductCode
  # AppsAndFeaturesEntries
  $Result.CandidateState.Installer[0]['AppsAndFeaturesEntries'] = $Info.AppsAndFeaturesEntries
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
