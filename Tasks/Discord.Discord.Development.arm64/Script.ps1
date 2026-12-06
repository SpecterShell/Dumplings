param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://updates.discord.com/distributions/app/manifests/latest?channel=development&platform=win&arch=arm64'

# Version
$Context.CurrentState.Version = $Object1.full.host_version -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = Join-Uri $Object1.full.url 'DiscordDevelopmentSetup.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Updated' {
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
    Submit-DumplingsTaskManifest -Context $Context
  }
}
