param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://cbs.wondershare.com/go.php?m=upgrade_info&pid=5387&version=11.0.0' | Read-ResponseContent | ConvertFrom-Xml

# Version
$Context.CurrentState.Version = $Object1.Respone.WhatNews.Item[0].Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://cc-download.wondershare.cc/cbs_down/pdfelement_$($Context.CurrentState.Version)_full5387.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://cc-download.wondershare.cc/cbs_down/pdfelement_64bit_$($Context.CurrentState.Version)_full5387.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.Respone.WhatNews.Item[0].Text.'#cdata-section' | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
