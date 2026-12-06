param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://tron-sg.bytelemon.com/api/sdk/check_update?pid=7094553681491663140&uid=1&branch=master&buildId='

# Version
$Context.CurrentState.Version = $Object1.data.manifest.win32.version.Split('.')[0..2] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.data.manifest.win32.extra.installers.ia32
}
if ($Object1.data.manifest.win32.extra.installers.ia32 -ne $Object1.data.manifest.win32.extra.installers.x64) {
  $Context.CurrentState.Installer += [ordered]@{
    Architecture = 'x64'
    InstallerUrl = $Object1.data.manifest.win32.extra.installers.x64
  }
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
