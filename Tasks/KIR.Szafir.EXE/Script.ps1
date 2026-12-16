param($Context)

$ExportKIRDownloadPage = Get-DumplingsTaskExport -From '#KIR' -Key 'KIRDownloadPage' | ConvertFrom-Html

$Object1 = $ExportKIRDownloadPage.SelectSingleNode('//div[@class="drivers__text" and contains(., "Szafir EXE version") and contains(., "Windows")]')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri $Object1.SelectSingleNode('./following-sibling::a[contains(@class, "drivers__link")]').Attributes['href'].Value
}
$VersionMatches = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)_b(\d+)')

# Version
$Context.CurrentState.Version = "$($VersionMatches.Groups[1].Value).$($VersionMatches.Groups[2].Value)"

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
