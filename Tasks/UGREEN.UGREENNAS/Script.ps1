param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://cloud.ugreengroup.com/api/system/v1/softVer/latest' -Method Post -Body (
  @{
    appNo = 'com.ugreenNas.win'
  } | ConvertTo-Json -Compress
) -ContentType 'application/json'

# Version
$Context.CurrentState.Version = $Object1.data.verName -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.pkgUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.data.pubTime | ConvertFrom-UnixTimeMilliseconds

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
