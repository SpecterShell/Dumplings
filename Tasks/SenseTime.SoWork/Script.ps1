param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://platform.senseaudio.cn/api/sensetype/latest' -Headers @{
  'x-platform' = 'Windows'
  'x-product'  = 'SenseAudio'
}

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = [uri]::EscapeUriString($Object1.file.Where({ $_.os -eq 'Windows x64' }, 'First')[0].resource)
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    if ([string]$Object1.change_log -match '(20\d{2}年\d{1,2}月\d{1,2}日)') {
      $Context.CurrentState.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
    }

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.change_log | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
