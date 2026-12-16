param($Context)

$ExportHMSDownloadPage = Get-DumplingsTaskExport -From '#HMS' -Key 'HMSDownloadPage'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl         = $InstallerUrl = $ExportHMSDownloadPage.Links.Where({ try { $_.href.Contains('.zip') -and $_.href.Contains('ixxat-cananalyser') } catch {} }, 'First')[0].href | Split-Uri -LeftPart 'Path'
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "$($InstallerUrl | Split-Path -LeafBase).exe"
    }
  )
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:-\d+)+)').Groups[1].Value.Replace('-', '.')

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
