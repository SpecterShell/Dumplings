param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://colony-labs-public.s3.us-east-2.amazonaws.com/windows-minimal-updater.txt' | Read-ResponseContent -Encoding 'windows-1252' | ConvertFrom-Ini

# Version
$Context.CurrentState.Version = $Object1.Scribe.ProductVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Scribe.URL
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
