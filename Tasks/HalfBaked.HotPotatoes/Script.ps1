param($Context)

$Prefix = 'https://hotpot.uvic.ca/'
$Object1 = Invoke-WebRequest -Uri $Prefix

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Content, 'Hot Potatoes version (\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
