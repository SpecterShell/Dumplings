param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://sedlog.rhul.ac.uk/download.html'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('setup') } catch {} }, 'First')[0].href | ConvertTo-Https
}

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, 'sedlog-(\d+(\.\d+)+)[-.]').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
