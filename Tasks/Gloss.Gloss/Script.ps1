param($Context)

$Response = Invoke-WebRequest -Uri 'https://glossbrowser.net/'
$null = $Response.Content -match 'https://updates\.glossbrowser\.net/[^"'']+Gloss-([\d.]+)-setup\.exe'

# Version
$Context.CurrentState.Version = $Matches[1]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Matches[0] | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
