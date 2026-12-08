param($Context)

# Download
$Object1 = Invoke-RestMethod -Uri 'https://static-xl.a.88cdn.com/json/xunlei_video_version_pc.json' -TimeoutSec 30
# Upgrade
$Object2 = Invoke-RestMethod -Uri 'http://upgrade.xl9.xunlei.com/pc?pid=2&cid=100039&v=6.2.3.580&os=10&t=2&lng=0804' -TimeoutSec 30

if ($Object2.code -eq 0 -and [ChunkVersion]$Object1.version -lt [ChunkVersion]$Object2.data.v) {
  # Version
  $Context.CurrentState.Version = $Object2.data.v

  # Installer
  $Context.CurrentState.Installer += [ordered]@{
    InstallerUrl = $Object2.data.url.Replace('xmpup', 'xmp')
  }
} else {
  # Version
  $Context.CurrentState.Version = $Object1.version

  # Installer
  $Context.CurrentState.Installer += [ordered]@{
    InstallerUrl = $Object1.url | ConvertTo-Https
  }
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    if ($Object2.code -eq 0 -and [ChunkVersion]$Object1.version -lt [ChunkVersion]$Object2.data.v) {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($TaskUpdate.CandidateState.Version)"

      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Object2.data.desc | Format-Text
      }
    } else {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $Object1.update_time | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Object1.content | Format-Text
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
