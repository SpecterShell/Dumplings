param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.kuaishouzt.com/rest/zt/appsupport/checkupgrade?appver=0.0.0.0&kpn=ACFUN_APP.LIVE.PC&kpf=WINDOWS_PC'

# Version
$Context.CurrentState.Version = $Object1.releaseInfo.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.releaseInfo.downloadUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.releaseInfo.message | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  # ReleaseNotesUrl
  $Context.CurrentState.Locale += [ordered]@{
    Key   = 'ReleaseNotesUrl'
    Value = $null
  }

  try {
    $Headers = @{ Referer = 'https://livetool.kuaishou.com' }
    $Key = (Invoke-RestMethod -Uri 'https://ytech-ai.kuaishou.cn/ytech/api/register' -Headers $Headers -SkipHeaderValidation).Split(':')[0]
    $Object2 = Invoke-RestMethod -Uri "https://ytech-ai.kuaishou.cn/ytech/api/virtual/reconstruct/record?api_key=${Key}&timestamp=$([System.DateTimeOffset]::Now.ToUnixTimeMilliseconds())" -Headers $Headers -SkipHeaderValidation

    $ReleaseNotesUrlNode = $Object2.data.data.Where({ $_.iconText.Contains($Context.CurrentState.Version.Split('.')[0..1] -join '.') }, 'First')
    if ($ReleaseNotesUrlNode) {
      # ReleaseNotesUrl
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $ReleaseNotesUrlNode[0].link
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
