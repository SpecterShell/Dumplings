param($Context)

$ReadInstallerInfo = {
  param([string]$Path)
  $ZipFile = [System.IO.Compression.ZipFile]::OpenRead($Path)
  try {
    $RelativeFilePath = $ZipFile.Entries.Where({ $_.FullName.EndsWith('.exe') }, 'First')[0].FullName.Replace('/', '\')
    [ordered]@{
      Version              = [regex]::Match($RelativeFilePath, '(\d+(?:\.\d+)+)').Groups[1].Value
      NestedInstallerFiles = @(
        [ordered]@{
          RelativeFilePath = $RelativeFilePath
        }
      )
    }
  } finally {
    $ZipFile.Dispose()
  }
}

$Object1 = Invoke-WebRequest -Uri 'https://www.onespan.com/resources/digipass-plug-eid-middleware-windows'
# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.zip') } catch {} }, 'First')[0].href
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
  # NestedInstallerFiles
  $Result.CandidateState.Installer[0]['NestedInstallerFiles'] = $Info.NestedInstallerFiles
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
