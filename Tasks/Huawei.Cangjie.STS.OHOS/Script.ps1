param($Context)

$Filename = $Global:DumplingsStorage.CangjieSTSPage.SelectSingleNode("//div[contains(@class, 'ivu-col') and contains(text(), 'cangjie-sdk-windows-x64-ohos-') and contains(text(), '.exe')]").InnerText.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Global:DumplingsStorage.CangjieSTSPrefix ([regex]::Match($Global:DumplingsStorage.CangjieVersionJS, "url:`"([^`"]+$([regex]::Escape($Filename))[^`"]+?)`"").Groups[1].Value)
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [regex]::Match($Global:DumplingsStorage.CangjieSTSPage.SelectSingleNode('//div[@class="subpage-content-time"]').InnerText, '(20\d{2}/\d{1,2}/\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $null
    }

    # ReleaseNotesUrl (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = Join-Uri $Global:DumplingsStorage.CangjieSTSPrefix $Global:DumplingsStorage.CangjieSTSPage.SelectSingleNode('//a[contains(., "版本说明")]').Attributes['href'].Value
    }

    $Object4 = Invoke-WebRequest -Uri ('https://docs.cangjie-lang.cn/docs' + [System.Web.HttpUtility]::ParseQueryString(([uri]$ReleaseNotesUrl).Query)['url']) | ConvertFrom-Html

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object4.SelectSingleNode('//main') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
