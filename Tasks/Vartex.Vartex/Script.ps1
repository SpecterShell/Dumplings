param($Context)

# Version
$BaseUrl = 'https://vartex.app/api/updater/download/'
$Response = Invoke-WebRequest -Uri ($BaseUrl + 'latest') -Method Head
if ($Response.Headers['Content-Disposition'][0] -notmatch 'filename="vartex_(\d+\.\d+\.\d+)_x64\.msi"') {
  throw 'Unexpected Vartex download filename'
}
$Context.CurrentState.Version = $Matches[1]

# Installer
$Url = $BaseUrl + $Context.CurrentState.Version
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Url
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  $Version = Get-TempFile -Uri $Url | Read-MsiProperty -Query "SELECT Value FROM Property WHERE Property='ProductVersion'"
  if ($Version -ne $Context.CurrentState.Version) {
    throw "Vartex MSI version mismatch: $Version"
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
