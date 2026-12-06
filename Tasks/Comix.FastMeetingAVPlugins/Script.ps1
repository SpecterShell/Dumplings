param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.hst.com/pages/download/tools/' | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//div[@class="list-date-dark-right" and contains(., "好视通视频插件")]')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl = $Object2.SelectSingleNode('.//a[contains(@href, ".exe")]').Attributes['href'].Value
}

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, 'V(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [regex]::Match($Object2.InnerText, '发布日期：(\d{4}-\d{1,2}-\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
