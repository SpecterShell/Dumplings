param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://aux-zlrkq6pata-ew.a.run.app/desktop-app/files'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Get-RedirectedUrl1st -Uri $Object1.Where({ $_.plattform -eq 'windows' -and $_.architecture -eq 'x64' }, 'First')[0].downloadUrl -Method Get
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
