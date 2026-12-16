param($Context)

$Cangjie = Get-DumplingsTaskExport -From '#Huawei.Cangjie'
$Filename = $Cangjie.CangjieSTSFilenames.Android
if ([string]::IsNullOrWhiteSpace($Filename)) {
  throw 'Missing Huawei Cangjie STS Android installer filename from #Huawei.Cangjie export.'
}
$UrlMatch = [regex]::Match($Cangjie.CangjieVersionJS, "url:`"([^`"]+$([regex]::Escape($Filename))[^`"]+?)`"")
if (-not $UrlMatch.Success) {
  throw "Could not match installer URL for Huawei Cangjie STS Android filename '$Filename'."
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Cangjie.CangjieSTSPrefix $UrlMatch.Groups[1].Value
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($Cangjie.CangjieSTSDateText, '(20\d{2}/\d{1,2}/\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $null
    }

    # ReleaseNotesUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = Join-Uri $Cangjie.CangjieSTSPrefix $Cangjie.CangjieSTSNotesHref
    }

    $Object4 = Invoke-WebRequest -Uri ('https://docs.cangjie-lang.cn/docs' + [System.Web.HttpUtility]::ParseQueryString(([uri]$ReleaseNotesUrl).Query)['url']) | ConvertFrom-Html

    # ReleaseNotes (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object4.SelectSingleNode('//main') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
