param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$InstallerUrl = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://klant.afas.nl/update-center/downloads'
  Read-PlaywrightLocator -Page $Page -Selector 'xpath=//a[contains(@href, ".exe") and contains(@href, "PccSetup7")]' -Property Attribute -AttributeName href
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  foreach ($Installer in $TaskUpdate.CandidateState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    Import-DumplingsPlugin 'Installer.InstallShield'
    $InstallerInfo = Get-InstallShieldMsiInfo -Path $InstallerFile -Name 'Profit Communication Center.msi'
    # RealVersion
    $TaskUpdate.CandidateState.RealVersion = $InstallerInfo.DisplayVersion
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
