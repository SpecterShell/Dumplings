param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.yuanfudao.com/tutor-app-version/win/app-versions/current' -Body @{
  _productId = '328'
  version    = $Context.Status.Contains('New') ? '6.83.0' : $Context.LastState.Version
}

# Version
$Context.CurrentState.Version = $Object1.currentVersion.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.currentVersion.url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.currentVersion.url64
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.alert.alertText | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
