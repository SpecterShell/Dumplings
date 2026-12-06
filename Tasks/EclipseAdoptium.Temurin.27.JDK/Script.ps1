param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://api.adoptium.net/v3/assets/latest/27/hotspot?image_type=jdk&os=windows').Content | ConvertFrom-Json -AsHashtable

# x64
$Object2 = $Object1 | Where-Object -FilterScript { $_.binary.architecture -eq 'x64' } | Select-Object -First 1
$VersionX64 = "$($Object2.version.major).$($Object2.version.minor).$($Object2.version.security).$(($Object2.version.Contains('patch') ? $Object2.version.patch * 100 : 0) + $Object2.version.build)"

# # arm64
# $Object3 = $Object1 | Where-Object -FilterScript { $_.binary.architecture -eq 'aarch64' } | Select-Object -First 1
# $VersionArm64 = "$($Object3.version.major).$($Object3.version.minor).$($Object3.version.security).$(($Object3.version.Contains('patch') ? $Object3.version.patch * 100 : 0) + $Object3.version.build)"

# if ($VersionX64 -ne $VersionArm64) {
#   Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${VersionX64}"
#   Write-DumplingsTaskLog -Context $Context -Message "arm64 version: ${VersionArm64}"
#   throw 'Inconsistent versions detected'
# }

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.binary.installer.link | ConvertTo-UnescapedUri
}
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'arm64'
#   InstallerUrl = $Object3.binary.installer.link | ConvertTo-UnescapedUri
# }

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.binary.updated_at.ToUniversalTime()

    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object2.release_link | ConvertTo-UnescapedUri
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
