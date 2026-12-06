param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://api.asklink.com/download/list').data.Where({ $_.clientType -eq 'WIN' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.url | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = $Object1.remark | ConvertFrom-Json

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object2.zh_CN | Format-Text
    }

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object2.en | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
