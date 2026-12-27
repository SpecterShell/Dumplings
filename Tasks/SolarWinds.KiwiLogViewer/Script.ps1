param($Context)

$ReadInstallerInfo = {
  param([string]$Path)
  $InstallerFileExtracted = $null
  $InstallerFile2Extracted = $null
  try {
    $InstallerFileExtracted = New-TempFolder
    7z.exe e -aoa -ba -bd -y -o"$InstallerFileExtracted" $Path 'SolarWinds Kiwi Log Viewer.exe' | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted 'SolarWinds Kiwi Log Viewer.exe'
    $InstallerFile2Extracted = New-TempFolder
    7z.exe e -aoa -ba -bd -y '-t#' -o"$InstallerFile2Extracted" $InstallerFile2 '2.msi' | Out-Host
    $InstallerFile3 = Join-Path $InstallerFile2Extracted '2.msi'
    Import-DumplingsPlugin 'Installer.MSI'
    [ordered]@{
      Version                = $InstallerFile3 | Read-ProductVersionFromMsi
      ProductCode            = $InstallerFile3 | Read-ProductCodeFromMsi
      AppsAndFeaturesEntries = @(
        [ordered]@{
          UpgradeCode   = $InstallerFile3 | Read-UpgradeCodeFromMsi
          InstallerType = 'msi'
        }
      )
    }
  } finally {
    if ($InstallerFile2Extracted) { Remove-Item -LiteralPath $InstallerFile2Extracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue }
    if ($InstallerFileExtracted) { Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue }
  }
}

$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'exe'
  InstallerUrl        = 'https://downloads.solarwinds.com/solarwinds/Release/Kiwi-KLV/SolarWinds-Kiwi-LogViewer-Eval.zip'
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
  # AppsAndFeaturesEntries
  $Result.CandidateState.Installer[0]['AppsAndFeaturesEntries'] = $Info.AppsAndFeaturesEntries
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
