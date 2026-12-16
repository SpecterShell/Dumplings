param($Context)

$ExportQNAPApps = Get-DumplingsTaskExport -From '#QNAP' -Key 'QNAPApps'

$Object1 = $ExportQNAPApps.docRoot.utility.application.Where({ $_.applicationName -eq 'NetBakPCAgent' }, 'First')[0].platform.Where({ $_.platformName -eq 'Windows' }, 'First')[0].software

# Version
$Context.CurrentState.Version = "$($Object1.version).$($Object1.buildNumber)"

# RealVersion
$Context.CurrentState.RealVersion = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.downloadURL[0]
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'zh-CN'
  InstallerUrl    = $Object1.downloadURL[0].Replace('//download.qnap.com/', '//download.qnap.com.cn/')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = (Invoke-RestMethod -Uri 'https://www.qnap.com/api/v1/release-notes/utility/NetBak%20PC%20Agent?locale=en').result.notes.Windows.Where({ $_.version -eq $Object1.version }, 'First')

    if ($Object2) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object2[0].note | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object3 = (Invoke-RestMethod -Uri 'https://www.qnap.com/api/v1/release-notes/utility/NetBak%20PC%20Agent?locale=zh-cn').result.notes.Windows.Where({ $_.version -eq $Object1.version }, 'First')

    if ($Object3 -and $Object3[0].note -ne $Object2[0].note) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Object3[0].note | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
