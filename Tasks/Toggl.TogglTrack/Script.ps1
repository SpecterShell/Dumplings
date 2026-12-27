param($Context)

Import-DumplingsPlugin 'Source.SquirrelReleases'
$Object1 = Invoke-WebRequest -Uri 'https://toggl.com/track/toggl-desktop/downloads/windows/stable/RELEASES' | Read-ResponseContent | ConvertFrom-SquirrelReleases | Where-Object -FilterScript { -not $_.IsDelta } | Sort-Object -Property { [ChunkVersion]$_.Version } -Bottom 1

# Version
$Context.CurrentState.Version = $Object1.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'exe'
  InstallerUrl  = 'https://toggl.com/track/toggl-desktop/downloads/windows/stable/TogglTrack-windows64.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck -AllowRollback
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
