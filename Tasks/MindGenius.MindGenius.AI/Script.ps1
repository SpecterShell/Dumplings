param($Context)

$ExportMindGeniusDownloadPage = Get-DumplingsTaskExport -From '#MindGenius.MindGenius' -Key 'MindGeniusDownloadPage'

$ReadInstallerInfo = {
  param([string]$Path)
  Import-DumplingsPlugin 'Installer.InstallShield'
  Get-InstallShieldMsiInfo -Path $Path -Name 'MindGenius AI.msi'
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportMindGeniusDownloadPage.Links.Where({ try { $_.href -match 'MindGeniusAI\.exe$' } catch {} }, 'First')[0].href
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
    return $Info.DisplayVersion
  }.GetNewClosure()
}
if ($Context.LastState -and -not [string]::IsNullOrWhiteSpace([string]$Context.LastState['LastModified'])) {
  $TrackingOptions['LegacyBaseline'] = @(@{ Validator = 'LastModified'; Values = @($Context.LastState['LastModified']) })
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking $TrackingOptions
if ($Result.NeedsMetadata -and $Result.Artifacts[0].Path) {
  $ArtifactPath = $Result.Artifacts[0].Path
  $Info = if ($ExtractedInfoByPath.ContainsKey($ArtifactPath)) { $ExtractedInfoByPath[$ArtifactPath] } else { & $ReadInstallerInfo $ArtifactPath }
  if ($Info.ProductCode) {
    # ProductCode
    $Result.CandidateState.Installer[0]['ProductCode'] = $Info.ProductCode
  }
  if ($Info.UpgradeCode) {
    # AppsAndFeaturesEntries
    $Result.CandidateState.Installer[0]['AppsAndFeaturesEntries'] = @(
      [ordered]@{
        UpgradeCode   = $Info.UpgradeCode
        InstallerType = 'msi'
      }
    )
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
