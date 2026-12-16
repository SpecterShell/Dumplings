$CangjiePrefix = 'https://cangjie-lang.cn/download'
$CangjieDownloadPage = Invoke-WebRequest -Uri $CangjiePrefix | ConvertFrom-Html
$LTSHrefNode = $CangjieDownloadPage.SelectSingleNode('//div[@class="download-version-item" and contains(.//div[@class="download-version-item-n"], "LTS Version")]//a')
$CangjieLTSPrefix = if ($null -ne $LTSHrefNode) { Join-Uri $CangjiePrefix $LTSHrefNode.Attributes['href'].Value } else { $null }
$CangjieSTSPrefix = Join-Uri $CangjiePrefix $CangjieDownloadPage.SelectSingleNode('//div[@class="download-version-item" and contains(.//div[@class="download-version-item-n"], "STS Version")]//a').Attributes['href'].Value
$CangjieSTSPage = Invoke-WebRequest -Uri $CangjieSTSPrefix | ConvertFrom-Html
$CangjieVersionJS = Invoke-RestMethod -Uri $CangjieSTSPage.SelectSingleNode('//script[contains(@src, "version") and contains(@src, ".js")]').Attributes['src'].Value
$STSDateNode = $CangjieSTSPage.SelectSingleNode('//div[@class="subpage-content-time"]')
$STSNotesNode = $CangjieSTSPage.SelectSingleNode('//a[contains(., "版本说明")]')
$STSDefaultNode = $CangjieSTSPage.SelectSingleNode("//div[contains(@class, 'ivu-col') and contains(text(), '.exe') and not(contains(text(), 'android')) and not(contains(text(), 'ohos'))]")
$STSAndroidNode = $CangjieSTSPage.SelectSingleNode("//div[contains(@class, 'ivu-col') and contains(text(), 'cangjie-sdk-windows-x64-android-') and contains(text(), '.exe')]")
$STSOHOSNode = $CangjieSTSPage.SelectSingleNode("//div[contains(@class, 'ivu-col') and contains(text(), 'cangjie-sdk-windows-x64-ohos-') and contains(text(), '.exe')]")

Publish-DumplingsTaskExport -Data ([ordered]@{
  CangjiePrefix       = $CangjiePrefix
  CangjieLTSPrefix    = $CangjieLTSPrefix
  CangjieSTSPrefix    = $CangjieSTSPrefix
  CangjieVersionJS    = [string]$CangjieVersionJS
  CangjieSTSDateText  = if ($null -ne $STSDateNode) { [string]$STSDateNode.InnerText } else { $null }
  CangjieSTSNotesHref = if ($null -ne $STSNotesNode) { [string]$STSNotesNode.Attributes['href'].Value } else { $null }
  CangjieSTSFilenames = [ordered]@{
    Default = if ($null -ne $STSDefaultNode) { $STSDefaultNode.InnerText.Trim() } else { $null }
    Android = if ($null -ne $STSAndroidNode) { $STSAndroidNode.InnerText.Trim() } else { $null }
    OHOS    = if ($null -ne $STSOHOSNode) { $STSOHOSNode.InnerText.Trim() } else { $null }
  }
})
