param($Context)

# x86
# $Object1 = $Global:DumplingsStorage.QNAPApps.docRoot.utility.application.Where({ $_.applicationName -eq 'com.qnap.qvrproclient' }, 'First')[0].platform.Where({ $_.platformName -eq 'WindowsX86' }, 'First')[0].software
# $VersionX86 = "$($Object1.version).$($Object1.buildNumber)"
# x64
$Object2 = $Global:DumplingsStorage.QNAPApps.docRoot.utility.application.Where({ $_.applicationName -eq 'com.qnap.qvrproclient' }, 'First')[0].platform.Where({ $_.platformName -eq 'WindowsX64' }, 'First')[0].software
$VersionX64 = "$($Object2.version).$($Object2.buildNumber)"

# if ($VersionX86 -ne $VersionX64) {
#   Write-DumplingsTaskLog -Context $Context -Message "x86 version: ${VersionX86}"
#   Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${VersionX64}"
#   throw 'Inconsistent versions detected'
# }

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'x86'
#   InstallerUrl = $Object1.downloadURL[0]
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.downloadURL[0]
}
# $Context.CurrentState.Installer += [ordered]@{
#   InstallerLocale = 'zh-CN'
#   Architecture    = 'x86'
#   InstallerUrl    = $Object1.downloadURL[0].Replace('//download.qnap.com/', '//download.qnap.com.cn/')
# }
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'zh-CN'
  Architecture    = 'x64'
  InstallerUrl    = $Object2.downloadURL[0].Replace('//download.qnap.com/', '//download.qnap.com.cn/')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object3 = (Invoke-RestMethod -Uri 'https://www.qnap.com/api/v1/release-notes/utility/QVR%20Pro%20Client?locale=en').result.notes.Windows.Where({ $_.version -eq $Object2.version }, 'First')

    if ($Object3) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object3[0].note | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object4 = (Invoke-RestMethod -Uri 'https://www.qnap.com/api/v1/release-notes/utility/QVR%20Pro%20Client?locale=zh-cn').result.notes.Windows.Where({ $_.version -eq $Object2.version }, 'First')

    if ($Object4 -and $Object4[0].note -ne $Object3[0].note) {
      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Object4[0].note | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
