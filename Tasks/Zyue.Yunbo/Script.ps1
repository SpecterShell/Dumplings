param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://public.zyue.wiki/desktop/update-windows-amd64.json'
$Version = ([string]$Object1.version).Trim()
if (-not $Version) {
  throw 'Yunbo version not found in update-windows-amd64.json'
}

# Version
$Context.CurrentState.Version = $Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = "https://public.zyue.wiki/desktop/yunbo-setup-$Version-amd64.exe"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    if ($Object1.date) {
      # ReleaseTime
      $Update.CandidateState.ReleaseTime = [datetimeoffset]::Parse([string]$Object1.date, [cultureinfo]::InvariantCulture).UtcDateTime
    }

    if ($Object1.notes) {
      $ReleaseNotes = ([string]$Object1.notes) | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      if ($ReleaseNotes) {
        # ReleaseNotes (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
