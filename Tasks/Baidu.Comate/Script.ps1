param($Context)

# x64
$Object1 = Invoke-RestMethod -Uri 'https://comate-ide.cdn.bcebos.com/updates/stable/win32/x64/user/latest.json'
# arm64
# $Object2 = Invoke-RestMethod -Uri 'https://comate-ide.cdn.bcebos.com/updates/stable/win32/arm64/user/latest.json'

# if ($Object1.productVersion -ne $Object2.productVersion) {
#   Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object1.productVersion)"
#   Write-DumplingsTaskLog -Context $Context -Message "arm64 version: $($Object2.productVersion)"
#   throw 'Inconsistent versions detected'
# }

# Version
$Context.CurrentState.Version = $Object1.productVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'x64'
  InstallerUrl    = $Object1.url
  InstallerSha256 = $Object1.sha256hash.ToUpper()
}
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture    = 'arm64'
#   InstallerUrl    = $Object2.url
#   InstallerSha256 = $Object2.sha256hash.ToUpper()
# }

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.timestamp | ConvertFrom-UnixTimeMilliseconds
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
