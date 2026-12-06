param($Context)

$Object1 = (
  Invoke-WebRequest -Uri 'https://api.xtool.com/efficacy/v1/package/version/latest' -Method Post -Body (
    @{
      domain         = 'atomm'
      region         = 'en'
      contentId      = 'xTool_win'
      contentVersion = $Context.Status.Contains('New') ? '1.0.14' : $Context.LastState.Version
      deviceId       = ''
    } | ConvertTo-Json -Compress
  ) -ContentType 'application/json'
).Content | ConvertFrom-Json -AsHashtable

if ($Object1.data.Count -eq 0) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object1.data.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.contents.Where({ $_.url.EndsWith('.exe') }, 'First')[0].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.data.publishTime | ConvertFrom-UnixTimeSeconds

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.description.en | Format-Text
    }
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.description.zh | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
