param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = [regex]::Match(
  (Invoke-PlaywrightFetch -Uri 'https://www.realvnc.com/en/connect/download/viewer/' -Headless -Stealth -SolveCloudflare -WaitSelector 'xpath=//script[@class="rvnc-mass-config"]').Content,
  '(?s)<script[^>]*class="rvnc-mass-config"[^>]*>(.*?)</script>'
).Groups[1].Value | ConvertFrom-Json

# Version
$Context.CurrentState.Version = $Object1.index.products.'realvnc-connect-viewer'.platforms.windows.latest_version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerUrl         = Join-Uri 'https://downloads.realvnc.com/download/file/realvnc-connect-viewer/' $Object1.index.products.'realvnc-connect-viewer'.platforms.windows.files.Where({ $_.arch -eq 'x64' -and $_.pkg -eq 'zip' }, 'First')[0].file
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "RealVNC-Connect-Viewer-$($Context.CurrentState.Version)-Windows.msi"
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
