param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.diskgenius.com/download.php' | ConvertFrom-Html

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.SelectSingleNode('//div[@class="fz1"]/span[1]').InnerText, '(\d+\.\d+\.\d+\.\d+)').Groups[1].Value

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version.Split('.')[0..2] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://download2.eassos.com/DGEngSetup$($Context.CurrentState.Version.Replace('.','')).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [regex]::Match(
      $Object1.SelectSingleNode('//div[@class="fz1"]').InnerText,
      '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})'
    ).Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

    if ($Object1.SelectSingleNode('//div[@class="ver"]').InnerText.Contains($Context.CurrentState.Version)) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object1.SelectSingleNode('//ul[@class="list"]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = curl -fsSLA $DumplingsInternetExplorerUserAgent 'https://www.diskgenius.cn/download.php' | Join-String -Separator "`n" | ConvertFrom-Html

    if ($Object2.SelectSingleNode('//ul[contains(@class, "logmenu")]/li[contains(@class, "cur")]').InnerText.Contains($Context.CurrentState.Version.Split('.')[0..2] -join '.')) {
      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Object2.SelectSingleNode('//div[@class="descrip"]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
