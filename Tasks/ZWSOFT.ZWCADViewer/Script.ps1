param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://upgrade-online.zwsoft.cn/zwcadviewer/Viewer/ZwServerUpdateConfig.xml' | Read-ResponseContent | ConvertFrom-Xml

# Version
$Context.CurrentState.Version = $Object1.ServerConfigs.ZWCADViewer_X64.'zh-CN'.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.ServerConfigs.ZWCADViewer_X64.'zh-CN'.mspSourceUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.ServerConfigs.ZWCADViewer_X64.'zh-CN'.content.Replace('^', "`n") | Format-Text
    }

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [regex]::Match($Object1.ServerConfigs.ZWCADViewer_X64.'zh-CN'.vernum, '(20\d{2}\.\d{2}\.\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
