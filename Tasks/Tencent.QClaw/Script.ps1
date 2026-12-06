param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://jprx.m.qq.com/data/4066/forward' -Method POST -Body '{"system_type":"win"}' -ContentType 'application/json'

# Version
$Context.CurrentState.Version = $Object1.data.resp.data.version_code

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.resp.data.download_url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.resp.data.update_content | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
