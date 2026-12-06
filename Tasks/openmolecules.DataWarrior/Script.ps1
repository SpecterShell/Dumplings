param($Context)

$Prefix = 'https://openmolecules.org/'
$Object1 = Invoke-WebRequest -Uri "${Prefix}datawarrior/download.html"

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Content, 'DataWarrior V(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.msi') } catch {} }, 'First')[0].href
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
