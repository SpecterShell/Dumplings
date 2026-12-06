param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://close.mtlab.meitu.com/api/v1/client/latest' -Body @{
  version = $Context.Status.Contains('New') ? '5.9.2' : $Context.LastState.Version
  system  = '1'
}

# Version
$Context.CurrentState.Version = $Object1.data.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = ($Object1.data.extension | ConvertFrom-Json).url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.data.updated_at.ToUniversalTime()

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.desc | ConvertFrom-Html | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl = 'https://yunxiu.meitu.com/document/daily-record'
    }

    $Object2 = Invoke-RestMethod -Uri 'https://api-compos.yunxiu.meitu.com/api/v1/client/article_category?with_article=1'

    $ReleaseNotesUrlObject = $Object2.data.data.Where({ $_.id -eq 2 }, 'First')[0].articles.Where({ $_.title.StartsWith("V$($Context.CurrentState.Version)") }, 'First')
    if ($ReleaseNotesUrlObject) {
      # ReleaseNotesUrl
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $ReleaseNotesUrl + '?id=' + $ReleaseNotesUrlObject[0].id
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
