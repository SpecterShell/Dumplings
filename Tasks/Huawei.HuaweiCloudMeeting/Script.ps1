param($Context)

# Global
$Object1 = Invoke-RestMethod -Uri "https://intl.meeting.huaweicloud.com/v1/usg/tms/softterm/version/query?userType=cloudlink-windows&currentVersion=$($Context.LastState.Version ?? '9.7.7')"
if ($Object1.isConsistent) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version for the global edition from the last state $($Context.LastState.Version) is the latest, skip checking"
  return
}

# China
$Object2 = Invoke-RestMethod -Uri "https://meeting.huaweicloud.com/v1/usg/tms/softterm/version/query?userType=cloudlink-windows&currentVersion=$($Context.LastState.Version ?? '9.7.7')"
if ($Object2.isConsistent) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version for the China edition from the last state $($Context.LastState.Version) is the latest, skip checking"
  return
}

if ($Object1.upgradeVersion -ne $Object2.upgradeVersion) {
  Write-DumplingsTaskLog -Context $Context -Message "Global version: $($Object1.upgradeVersion)"
  Write-DumplingsTaskLog -Context $Context -Message "China version: $($Object2.upgradeVersion)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object1.upgradeVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.versionPath
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'zh-CN'
  InstallerUrl    = $Object2.versionPath
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.versionDescriptionEn | Format-Text
    }
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object2.versionDescription | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
