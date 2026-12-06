param($Context)

# x64 user
$Object1 = Invoke-RestMethod -Uri 'https://center.qoder.sh/algo/api/update/win32-x64-user/stable/latest'
# x64 machine
$Object2 = Invoke-RestMethod -Uri 'https://center.qoder.sh/algo/api/update/win32-x64/stable/latest'
# arm64 user
# $Object3 = Invoke-RestMethod -Uri 'https://center.qoder.sh/algo/api/update/win32-arm64-user/stable/latest'
# arm64 machine
# $Object4 = Invoke-RestMethod -Uri 'https://center.qoder.sh/algo/api/update/win32-arm64/stable/latest'

# if (@(@($Object1, $Object2, $Object3, $Object4) | Sort-Object -Property { $_.productVersion } -Unique).Count -gt 1) {
#   Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64 user: $($Object1.productVersion), x64 machine: $($Object2.productVersion), arm64 user: $($Object3.productVersion), arm64 machine: $($Object4.productVersion)"
#   return
# }
if ($Object1.productVersion -ne $Object2.productVersion) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64 user: $($Object1.productVersion), x64 machine: $($Object2.productVersion)"
  return
}

# Version
$Context.CurrentState.Version = $Object1.productVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  Scope        = 'user'
  InstallerUrl = $Object1.url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  Scope        = 'machine'
  InstallerUrl = $Object2.url
}
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'arm64'
#   Scope        = 'user'
#   InstallerUrl = $Object3.url
# }
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'arm64'
#   Scope        = 'machine'
#   InstallerUrl = $Object4.url
# }

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.timestamp | ConvertFrom-UnixTimeMilliseconds
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://docs.qoder.com/release-notes/desktop' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[contains(./div[last()]/text(), '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
