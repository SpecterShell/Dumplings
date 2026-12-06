param($Context)

# x86
$Object1 = Invoke-RestMethod -Uri 'https://meeting.tencent.com/web-service/query-download-info?q=[{"package-type":"rooms","channel":"1410000391","platform":"windows"}]&nonce=AAAAAAAAAAAAAAAA'
# x64
$Object2 = Invoke-RestMethod -Uri 'https://meeting.tencent.com/web-service/query-download-info?q=[{"package-type":"rooms","channel":"1410000391","platform":"windows","arch":"x86_64"}]&nonce=AAAAAAAAAAAAAAAA'

if ($Object1.'info-list'[0].version -ne $Object2.'info-list'[0].version) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.'info-list'[0].version)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object2.'info-list'[0].version)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object2.'info-list'[0].version

# Installer

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.'info-list'[0].url.Replace('.officialwebsite', '')
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.'info-list'[0].url.Replace('.officialwebsite', '')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.'info-list'[0].'sub-date' | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
