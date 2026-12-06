param($Context)

$Prefix = 'https://v.qq.com/download.html'
$Object1 = Invoke-WebRequest -Uri $Prefix | ConvertFrom-Html
$Object2 = Invoke-RestMethod -Uri (Join-Uri $Prefix $Object1.SelectSingleNode('//script[contains(@src, "index") and contains(@src, ".js")]').Attributes['src'].Value)
$SchemaKey = [regex]::Match($Object2, 'schemaid:"downloadpage_config",schemakey:"([^"]+)"').Groups[1].Value
$Object3 = (Invoke-RestMethod -Uri "https://cache.wuji.qq.com/x/api/wuji_cache/object?appid=vqqcom&schemaid=downloadpage_config&schemakey=${SchemaKey}").data.Where({ $_.app -eq 'Windows' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object3.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object3.downloadLink.Replace('dldir1.qq.com', 'dldir1v6.qq.com')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object3.updateDate.ToUniversalTime()

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object3.versionDetail | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
