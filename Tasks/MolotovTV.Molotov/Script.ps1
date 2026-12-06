param($Context)

# x86
# $Object1 = Invoke-RestMethod -Uri 'https://desktop-app.molotov.tv/stable/win32/ia32/manifest.json'
# x64
$Object2 = Invoke-RestMethod -Uri 'https://desktop-app.molotov.tv/stable/win32/x64/manifest.json'

# if ($Object1.version -ne $Object2.version) {
#   Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.version)"
#   Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object2.version)"
#   throw 'Inconsistent versions detected'
# }

# Version
$Context.CurrentState.Version = $Object2.version

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'x86'
#   InstallerUrl = $Object1.url | ConvertTo-UnescapedUri
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
