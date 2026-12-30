param($Context)

$Object1 = Invoke-RestMethod -Uri "https://tron.jiyunhudong.com/api/sdk/check_update2?pid=7670794020779465006&uid=00000000-0000-0000-0000-000000000000&buildId=1"
if ($Object1.err_code -ne 0 -or -not $Object1.data.needUpdate) {
  throw "The Tron update API did not return an update candidate (err_code=$($Object1.err_code))."
}
$Manifest = $Object1.data.manifest.win32
$Region = @($Manifest.urls) | Where-Object { $_.region -eq 'cn' } | Select-Object -First 1
if (-not $Region) { $Region = @($Manifest.urls) | Select-Object -First 1 }
if (-not $Region.download_urls.x64) { throw 'The Tron update manifest has no win32 x64 installer.' }

# Version
$Context.CurrentState.Version = $Manifest.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Region.download_urls.x64
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Manifest.extra.upload_date | ConvertFrom-UnixTimeMilliseconds

    if (-not [string]::IsNullOrWhiteSpace($Object1.data.releaseNote)) {
      # ReleaseNotes (zh-CN)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Object1.data.releaseNote | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
