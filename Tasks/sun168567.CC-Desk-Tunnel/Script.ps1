param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Setup = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 graphical installer' -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'Setup' -and $_.name -notmatch 'arm64|update' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Setup.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }

    $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
    $AllNodes = @($ReleaseNotesDocument.ChildNodes)
    $HrIndex = -1
    for ($i = 0; $i -lt $AllNodes.Count; $i++) {
      if ($AllNodes[$i].Name -eq 'hr') { $HrIndex = $i; break }
    }
    if ($HrIndex -lt 0) {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No hr separator found for version $($Update.CandidateState.Version)"
    }
    $ReleaseNotesNodes = @($AllNodes | Select-Object -Skip ($HrIndex + 1)) | Where-Object { $_.Name -ne '#text' -and -not [string]::IsNullOrWhiteSpace($_.InnerText) }
    # ReleaseNotes (zh-CN)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
