param($Context)

$Prefix = 'https://greynut.com/LuxaforPomodoroTimerApp/win/'

$Object1 = Invoke-WebRequest -Uri $Prefix

$Prefix += $Object1.Links.Where({ try { $_.href.StartsWith('v') } catch {} }).href | Sort-Object -Property { [ChunkVersion]($_) } -Bottom 1

$Object2 = Invoke-WebRequest -Uri $Prefix

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object2.Links.Where({ try { $_.href.EndsWith('.msi') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
