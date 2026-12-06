param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://infobox.cubejoy.com/data.ashx?JsonData=%7B%22Code%22:%2210030%22%7D'

# Version
$Context.CurrentState.Version = $Object1.result.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://download.cubejoy.com/app/$($Context.CurrentState.Version)/CubeSetup_v$($Context.CurrentState.Version).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $ReleaseNotesContent = $Object1.result.whatisnew | Split-LineEndings

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesContent[0], '(\d{4}-\d{1,2}-\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesContent | Select-Object -Skip 1 | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
