param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.hellofont.cn/api/system/client-channel?platform=windows&channel=official'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl = $Object1.link | ConvertTo-UnescapedUri
}

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '(\d+(?:\.\d+){2,})').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $ReleaseNotesObject = $null

    $Object2 = (Invoke-RestMethod -Uri 'https://www.hellofont.cn/api/system/client-version').Where({ $_.PlatformId -eq 0 }, 'First')[0]
    if ($Object2.Version -eq $Context.CurrentState.Version) {
      $ReleaseNotesObject = $Object2
    } else {
      $Object3 = (Invoke-RestMethod -Uri 'https://back2.hellofont.cn/ziyou/ClientManagement/api/ClientVersion/HistoryClientVersionList' -Method Post -Body @{ PlatformId = '0' }).List.Where({ $_.Version -eq $Context.CurrentState.Version }, 'First')
      if ($Object3) {
        $ReleaseNotesObject = $Object3[0]
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No release notes for version $($Context.CurrentState.Version)"
      }
    }

    if ($ReleaseNotesObject) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
        $ReleaseNotesObject.TimeStamp,
        'yyyyMMddHHmmssfff',
        $null
      ) | ConvertTo-UtcDateTime -Id 'China Standard Time'

      $ReleaseNotesList = @()
      if ($ReleaseNotesObject.News) {
        $ReleaseNotesList += '新增功能：'
        $ReleaseNotesList += $ReleaseNotesObject.News | ConvertTo-UnorderedList | Format-Text
      }
      if ($ReleaseNotesObject.Bugs) {
        $ReleaseNotesList += '问题修复：'
        $ReleaseNotesList += $ReleaseNotesObject.Bugs | ConvertTo-UnorderedList | Format-Text
      }
      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesList | Format-Text
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
