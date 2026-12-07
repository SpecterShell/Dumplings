param($Context)

# Download
$Object1 = Invoke-WebRequest -Uri 'https://qq.pinyin.cn/' | ConvertFrom-Html
$Version1 = [regex]::Match(
  $Object1.SelectSingleNode('//*[@id="banner_box_pinyin"]/div[2]/div[2]/p[1]').InnerText,
  '([\d\.]+)'
).Groups[1].Value

# Upgrade
$Object2 = Invoke-RestMethod -Uri 'https://config.android.qqpy.sogou.com/update?fr=pypc' -Method Post -Body (
  @{
    'CSoftID'     = 14
    'CVer'        = '6.2.5507.400'
    'Cmd'         = 1
    'GUID'        = '000000000'
    'TriggerMode' = 4
  } | ConvertTo-Json -Compress
)
$Version2 = $Object2.NewVer

# Version
$Context.CurrentState.Version = [ChunkVersion]$Version1 -lt [ChunkVersion]$Version2 ? $Version2 : $Version1

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://ime.sogoucdn.com/QQPinyin_Setup_$($Context.CurrentState.Version).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  try {
    if ([ChunkVersion]$Version1 -lt [ChunkVersion]$Version2) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Object2.Desp.Replace("`r`r", "`r") | Split-LineEndings | Select-Object -Skip 1 | Format-Text
      }
    } else {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match(
        $Object1.SelectSingleNode('//*[@id="banner_box_pinyin"]/div[2]/div[2]/p[2]').InnerText,
        '(\d{4}\.\d{1,2}\.\d{1,2})'
      ).Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      $Object3 = Invoke-RestMethod -Uri 'https://qq.pinyin.cn/js/history_info_pc.js' | Get-EmbeddedJson -StartsFrom 'var pcinfo = ' | ConvertFrom-Json

      $ReleaseNotesObject = $Object3.vHistory.Where({ $_.version.Contains($TaskUpdate.CandidateState.Version) }, 'First')
      if ($ReleaseNotesObject) {
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesObject[0].version_features | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
