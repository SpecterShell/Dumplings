param($Context)

$Prefix = 'https://www.pencil9.com/harmony-download.html'
$Object1 = Invoke-WebRequest -Uri $Prefix

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href -match 'HarmonyAutodeskPlugins_(\d+(_\d+)+)\.msi$' } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = $Matches[1] -replace '_', '.'

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
