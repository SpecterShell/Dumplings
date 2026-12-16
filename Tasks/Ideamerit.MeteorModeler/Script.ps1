param($Context)

$ExportIdeameritDownloadPage = Get-DumplingsTaskExport -From '#Ideamerit' -Key 'IdeameritDownloadPage' | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $ExportIdeameritDownloadPage.SelectSingleNode('//a[contains(@href, "Meteor%20Modeler") and contains(@href, "x64") and contains(@href, ".exe")]').Attributes['href'].Value | ConvertTo-UnescapedUri
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
