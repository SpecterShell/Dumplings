param($Context)

# x64
$Prefix1 = 'https://presono-desktop-app.s3-eu-west-1.amazonaws.com/'
$Object1 = Invoke-RestMethod -Uri "${Prefix1}latest.yml" | ConvertFrom-Yaml
# arm64
$Prefix2 = 'https://presono-desktop-app-arm.s3-eu-west-1.amazonaws.com/'
$Object2 = Invoke-RestMethod -Uri "${Prefix2}latest.yml" | ConvertFrom-Yaml

if ($Object1.version -ne $Object2.version) {
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object1.version)"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 version: $($Object2.version)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = Join-Uri $Prefix1 $Object1.files[0].url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = Join-Uri $Prefix2 $Object2.files[0].url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = Join-Uri $Prefix1 $Object1.files[0].url "presono-Setup.$($Context.CurrentState.Version).msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
