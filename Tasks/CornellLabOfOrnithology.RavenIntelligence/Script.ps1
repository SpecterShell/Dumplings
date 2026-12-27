param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://updates.ravensoundsoftware.com/updates/workbench/raven_intelligence/win_x64/update.json'

# Version
$Context.CurrentState.Version = $Object1.versionId.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = Join-Uri $Object1.downloadLocation $Object1.platformFileList.Where({ $_.platform -eq 'win_x64' }, 'First')[0].filename
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  foreach ($Installer in $TaskUpdate.CandidateState.Installer) {
    $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
    $ExtractedPath = New-TempFolder

    try {
      7z.exe e -aoa -ba -bd -y '-t#' "-o$ExtractedPath" $InstallerFile '2.msi' | Out-Host
      $MsiPath = Join-Path $ExtractedPath '2.msi'
      Import-DumplingsPlugin 'Installer.MSI'
      $MsiInfo = Get-MsiInstallerInfo -Path $MsiPath
      # RealVersion
      $TaskUpdate.CandidateState.RealVersion = $MsiInfo.DisplayVersion
      # ProductCode
      $Installer.ProductCode = $MsiInfo.ProductCode
      # AppsAndFeaturesEntries
      $Installer.AppsAndFeaturesEntries = @(
        [ordered]@{
          UpgradeCode   = $MsiInfo.UpgradeCode
          InstallerType = $MsiInfo.InstallerType
        }
      )
    } finally {
      Remove-Item -LiteralPath $ExtractedPath -Recurse -Force -ErrorAction SilentlyContinue
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
