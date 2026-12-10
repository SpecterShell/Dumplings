param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Release.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'Setup' -and $_.name -notmatch 'portable|update' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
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
    $AllNodes = $AllNodes | Where-Object { $_.Name -ne '#text' -and -not [string]::IsNullOrWhiteSpace($_.InnerText) }

    $EnglishHeadingIndex = -1
    $ChineseHeadingIndex = -1
    $StopIndex = $AllNodes.Count
    for ($i = 0; $i -lt $AllNodes.Count; $i++) {
      $Node = $AllNodes[$i]
      if ($Node.Name -match '^h[1-6]$') {
        if ($EnglishHeadingIndex -lt 0 -and $Node.InnerText -notmatch '[一-鿿]') { $EnglishHeadingIndex = $i }
        if ($ChineseHeadingIndex -lt 0 -and $Node.InnerText -match '[一-鿿]') { $ChineseHeadingIndex = $i }
      }
      if ($Node.InnerText -match 'Checksums are in\b' -and $StopIndex -eq $AllNodes.Count) { $StopIndex = $i }
    }

    if ($ChineseHeadingIndex -lt 0) {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No Chinese ReleaseNotes heading found for version $($Update.CandidateState.Version)"
    }
    if ($StopIndex -eq $AllNodes.Count) {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No 'Checksums are in' stop marker found for version $($Update.CandidateState.Version)"
    }

    if ($EnglishHeadingIndex -ge 0) {
      # ReleaseNotes (en-US)
      $EnglishEndIndex = if ($ChineseHeadingIndex -gt $EnglishHeadingIndex) { $ChineseHeadingIndex } else { $StopIndex }
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = @($AllNodes | Select-Object -Skip $EnglishHeadingIndex -First ($EnglishEndIndex - $EnglishHeadingIndex)) | Get-TextContent | Format-Text
      }
    }

    if ($ChineseHeadingIndex -ge 0) {
      # ReleaseNotes (zh-CN)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = @($AllNodes | Select-Object -Skip $ChineseHeadingIndex -First ($StopIndex - $ChineseHeadingIndex)) | Get-TextContent | Format-Text
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
