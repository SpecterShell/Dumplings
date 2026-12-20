param($Context)

$Client = (Invoke-RestMethod -Uri 'https://pan.baidu.com/disk/cmsdata?do=client').guanjia

# Version
if ($Client.version -notmatch 'V((\d+\.\d+\.\d+)\.\d+)$') {
  throw 'Missing or invalid Baidu Netdisk client version'
}
$Context.CurrentState.Version = $Matches[1]
$Context.CurrentState.RealVersion = $Matches[2]

# Installer (url_1 is a legacy build)
$Version = [regex]::Escape($Context.CurrentState.Version)
if ($Client.url -notmatch "^https://[^/]+/.*/BaiduNetdisk_$Version\.exe$" -or
    $Client.url_2 -notmatch "^https://[^/]+/.*/BaiduNetdisk_${Version}_x64\.exe$") {
  throw "Expected both x86 and x64 installers for Baidu Netdisk $($Context.CurrentState.Version)"
}

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Client.url
}
$Context.CurrentState.Installer += [ordered]@{
  # Share the x86 installer settings even when the reference manifest is x86-only.
  Query        = [ordered]@{ Architecture = 'x86' }
  Architecture = 'x64'
  InstallerUrl = $Client.url_2
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Client.publish | Get-Date | ConvertTo-UtcDateTime -Id 'China Standard Time'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotes (zh-CN)
    $Release = (Invoke-RestMethod -Uri 'https://pan.baidu.com/disk/cmsdata?platform=guanjia').list |
      Where-Object { $_.version -eq $Client.version } | Select-Object -First 1
    if ($Release.detail) {
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Release.detail | ForEach-Object -Process { @($_.title) + $_.more } | Format-Text | ConvertTo-OrderedList
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
