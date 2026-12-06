param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://dwversion.openmolecules.org/?what=properties' | ConvertFrom-Ini

# Version
$Context.CurrentState.Version = $Object1._.manual_update_version -replace '^v' -replace '0+(?!\.|$)'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://openmolecules.org/datawarrior/datawarrior$($Context.CurrentState.Version.Replace('.', '')).msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
