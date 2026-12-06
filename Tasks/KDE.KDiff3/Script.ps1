param($Context)

$Prefix = 'https://download.kde.org/stable/kdiff3/'

$Object1 = Invoke-WebRequest -Uri $Prefix

$InstallerName = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') } catch {} }).href | Sort-Object -Property { [ChunkVersion]$_ } -Bottom 1

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerName, 'kdiff3-(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $InstallerName
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
