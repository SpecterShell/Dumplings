param($Context)

$Prefix = 'https://download.zerotier.com/RELEASES/'

$Object1 = Invoke-WebRequest -Uri $Prefix

# Version
$Context.CurrentState.Version = $Object1.Links.ForEach({ try { if ($_.href -match '^(\d+(?:\.\d+)+)/$') { $Matches[1] } } catch {} }) | Sort-Object -Property { [ChunkVersion]($_) } -Bottom 1

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "${Prefix}$($Context.CurrentState.Version)/dist/ZeroTierOne.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
