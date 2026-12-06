param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://hio-api.jd.com/rest/v1/clientver/check/upgrade' -Method Post -Headers @{
  'X-DeviceUuid'    = (New-Guid).Guid.Replace('-', '').ToLower()
  'X-Timestamp'     = [System.DateTimeOffset]::Now.ToUnixTimeMilliseconds()
  'X-TenantCode'    = 'CN.JD.GROUP'
  'X-ClientFlag'    = '01'
  'X-ClientVersion' = $Context.Status.Contains('New') ? '3099' : $Context.LastState.Version.Replace('.', '')
  'X-OS'            = 'windows'
} -Body '{}' -ContentType 'application/json'

if ($Object1.content.needUpgrade -eq 0) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$RawVersionLength = $Object1.content.clientVersion.ToString().Length
$Context.CurrentState.Version = $Object1.content.clientVersion.ToString().Insert($RawVersionLength - 1, '.').Insert($RawVersionLength - 2, '.').Insert($RawVersionLength - 3, '.')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.content.files.Where({ $_.fileType -eq '.exe' })[0].fileUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.content.updateTime | Get-Date | ConvertTo-UtcDateTime -Id 'China Standard Time'

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.content.remark | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
