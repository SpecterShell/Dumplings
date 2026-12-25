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
  Architecture  = 'x64'
  InstallerType = 'inno'
  Scope         = 'user'
  InstallerUrl  = $Object1.url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  Scope         = 'machine'
  InstallerUrl  = $Object2.url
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
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.timestamp | ConvertFrom-UnixTimeMilliseconds
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://changelog.qoder.com/ide' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[@data-component-part='update-description' and normalize-space(.)='$($TaskUpdate.CandidateState.Version)']")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectSingleNode("ancestor::div[contains(@class, 'update')][1]//div[@data-component-part='update-content']") | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object3 = Invoke-WebRequest -Uri 'https://changelog.qoder.cn/ide' | ConvertFrom-Html

    $ReleaseNotesCNTitleNode = $Object3.SelectSingleNode("//div[@data-component-part='update-description' and normalize-space(.)='$($TaskUpdate.CandidateState.Version)']")
    if ($ReleaseNotesCNTitleNode) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesCNTitleNode.SelectSingleNode("ancestor::div[contains(@class, 'update')][1]//div[@data-component-part='update-content']") | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
