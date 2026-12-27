param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$InstallerUrl = Use-PlaywrightPage -Stealth -Headless {
  param($Page)

  $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.bankid.com/en/business/enterprise'
  (Read-PlaywrightLocator -Page $Page -Selector 'a[href$=".zip"]' -Property Attribute -AttributeName href).Trim()
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:_\d+)+)').Groups[1].Value.Replace('_', '.')

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'BankID.msi' | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted 'BankID.msi'
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile2 | Read-ProductVersionFromMsi
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
