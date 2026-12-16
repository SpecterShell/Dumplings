param($Context)

$ExportNeocomSoftwareDownloadPage = Get-DumplingsTaskExport -From '#NeocomSoftware' -Key 'NeocomSoftwareDownloadPage'

$InstallerUrl = $ExportNeocomSoftwareDownloadPage.Links.Where({ try { $_.href.EndsWith('.zip') -and $_.href.Contains('TRBOnet.Enterprise') } catch {} }, 'First')[0].href

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType        = 'zip'
  NestedInstallerType  = 'exe'
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "$($InstallerUrl | Split-Path -LeafBase).exe"
    }
  )
  InstallerUrl         = $InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
