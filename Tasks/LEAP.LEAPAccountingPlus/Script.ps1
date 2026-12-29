param($Context)

$Release = Invoke-DumplingsTaskSource | Where-Object -FilterScript { -not $_.IsDelta } | Sort-Object -Property { [ChunkVersion]$_.Version } -Bottom 1

# Version
$Context.CurrentState.Version = $Release.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = "https://updates.leapaws.com.au/fiona-updates/win32/x64/live/$($Context.CurrentState.Version)/LEAP%20Accounting%20Plus-$($Context.CurrentState.Version)%20Setup.exe"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
