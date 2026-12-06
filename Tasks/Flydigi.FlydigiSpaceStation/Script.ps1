param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.flydigi.com/pc/Update/software'

# Version
$Context.CurrentState.Version = $Object1.data.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.info | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
