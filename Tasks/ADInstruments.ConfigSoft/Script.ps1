param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = Use-PlaywrightPage -Stealth -Screenshot {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.adinstruments.com/support/downloads/windows/configsoft'
  Read-PlaywrightPageContent -Page $Page
} | Get-EmbeddedLinks

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $InstallerUrl = Get-RedirectedUrl -Uri $Object1.Where({ try { $_.href.EndsWith('.zip') } catch {} }, 'First')[0].href
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $InstallerUrl
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl
  $InstallerFileExtracted = Expand-TempArchive -Path $InstallerFile -RelativeFilePath 'ConfigSoft 64bit\setup.exe' -CollisionAction Rename
  try {
    # RealVersion
    Import-DumplingsPlugin 'Installer.InstallShield'
    $TaskUpdate.CandidateState.RealVersion = (Get-InstallShieldMsiInfo -Path (Join-Path $InstallerFileExtracted 'ConfigSoft 64bit\setup.exe') -Name 'ConfigSoft.msi').DisplayVersion
  } finally {
    Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
