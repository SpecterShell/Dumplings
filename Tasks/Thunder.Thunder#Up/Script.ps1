param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://upgrade-pc-ssl.xunlei.com/pc' -Body @{
  v   = $Context.Status.Contains('New') ? '12.1.2' : $Context.LastState.Version
  os  = '10'
  t   = '2'
  lng = '0804'
}

if ($Object1.code -ne 0) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message $Object1.content
  return
}

# Version
$Context.CurrentState.Version = $Object1.data.v

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.url_x64.Replace('://upgrade.down.sandai.net/', '://down.sandai.net/').Replace('up.exe', 'xl.exe')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.desc | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
