param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = (Invoke-PlaywrightFetch -Uri 'https://www.realvnc.com/en/connect/download/vnc/' -Headless -Stealth -SolveCloudflare -WaitSelector 'xpath=//option[contains(@data-file, "-msi.zip")]').Content | ConvertFrom-Html

$InstallerUrl = $Object1.SelectSingleNode('//option[contains(@data-file, "-msi.zip")]').Attributes['data-file'].Value

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '(\d+(?:\.\d+){2,})').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerUrl         = $InstallerUrl
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "VNC-Server-$($Context.CurrentState.Version)-Windows-64bit.msi"
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile $TaskUpdate.CandidateState.Installer[0].NestedInstallerFiles[0].RelativeFilePath | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted $TaskUpdate.CandidateState.Installer[0].NestedInstallerFiles[0].RelativeFilePath | Get-Item
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile2 | Read-ProductVersionFromMsi
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
