param($Context)

$Object1 = Invoke-RestMethod -Uri 'http://everauto.net:8080/up/ztv.ini' | ConvertFrom-Ini

# Version
$Context.CurrentState.Version = $Object1.base.newver

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.base.url.Replace('_Update', '_Setup')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.base.time | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotes (zh-CN)
    $ReleaseNotes = foreach ($KVP in $Object1.update.GetEnumerator()) {
      if (-not $KVP.Value.Contains('其它修复和改进') -and $KVP.Value -notmatch '^V(\d+(?:\.\d+)+) ') {
        $KVP.Value
      } else {
        break
      }
    }
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotes | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
