param($Context)

$Prefix = Join-Uri $Global:DumplingsStorage.CangjiePrefix $Global:DumplingsStorage.CangjieDownloadPage.SelectSingleNode('//div[@class="download-version-item" and contains(.//div[@class="download-version-item-n"], "LTS Version")]//a').Attributes['href'].Value
$Object1 = Invoke-WebRequest -Uri $Prefix | ConvertFrom-Html
$Filename = $Object1.SelectSingleNode("//div[contains(@class, 'ivu-col') and contains(text(), '.exe')]").InnerText.Trim()
$Object3 = Invoke-RestMethod -Uri $Object1.SelectSingleNode('//script[contains(@src, "version") and contains(@src, ".js")]').Attributes['src'].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix ([regex]::Match($Object3, "url:`"([^`"]+$([regex]::Escape($Filename))[^`"]+?)`"").Groups[1].Value)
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
      Value  = $ReleaseNotesUrl = Join-Uri $Prefix $Object1.SelectSingleNode('//a[contains(., "版本说明")]').Attributes['href'].Value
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
