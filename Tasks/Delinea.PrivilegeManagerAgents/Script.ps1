param($Context)

$ExportDelineaDownloadPage = Get-DumplingsTaskExport -From '#Delinea' -Key 'DelineaDownloadPage' | ConvertFrom-Html

$Object1 = $ExportDelineaDownloadPage.SelectSingleNode('//tr[contains(./td[2], "Bundled Privilege Manager Agent")]')

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.SelectSingleNode('./td[1]').InnerText, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.SelectSingleNode('./td[2]//a').Attributes['href'].Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
