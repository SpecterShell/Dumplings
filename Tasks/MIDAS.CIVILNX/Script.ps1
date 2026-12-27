param($Context)

$ReadInstallerInfo = {
  param([string]$Path)
  $InstallerFileExtracted = New-TempFolder
  try {
    7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Path 'MIDAS CIVIL NX.msi' | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted 'MIDAS CIVIL NX.msi'
    Import-DumplingsPlugin 'Installer.MSI'
    [ordered]@{
      Version                = $InstallerFile2 | Read-ProductVersionFromMsi
      ProductCode            = $InstallerFile2 | Read-ProductCodeFromMsi
      AppsAndFeaturesEntries = @([ordered]@{ UpgradeCode = $InstallerFile2 | Read-UpgradeCodeFromMsi })
    }
  } finally {
    Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
  }
}

$Object1 = Invoke-WebRequest -Uri 'https://support.midasuser.com/hc/en-us/articles/36302932646809-CIVIL-NX-Installation-Files'
# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.zip') -and $_.href.Contains('MSI') } catch {} }, 'First')[0].href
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
