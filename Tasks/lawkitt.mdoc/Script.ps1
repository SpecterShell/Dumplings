param($Context)

$Release = Invoke-DumplingsTaskSource
$Tag = [string]$Release.tag_name
if ([string]::IsNullOrWhiteSpace($Tag)) {
  throw 'GitHub release did not return a tag_name.'
}
$Version = $Tag -replace '^v'
$AssetName = "mdoc_${Version}_x64-setup.exe"
$Assets = @($Release.assets | Where-Object { $_.name -ceq $AssetName })
if ($Assets.Count -ne 1) {
  throw "Expected one asset named '${AssetName}' in release '${Tag}', found $($Assets.Count)."
}

# Version
$Context.CurrentState.Version = $Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Assets[0].browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Release.body)) {
      $Document = ($Release.body -replace '(?s)^> .*?\r?\n## Highlights\s+', '') | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Notes = for ($Node = $Document.FirstChild; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'h1' -and $Node.InnerText.Trim() -eq $Release.tag_name) { continue }
        $Node
      }
      $FormattedNotes = $Notes | Get-TextContent | Format-Text
      if ($FormattedNotes -and $FormattedNotes.Length -gt 10000) {
        $End = $FormattedNotes.LastIndexOf("`n- ", 9800)
        $FormattedNotes = if ($End -gt 0) { $FormattedNotes.Substring(0, $End).TrimEnd() }
      }
      if ($FormattedNotes) {
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $FormattedNotes
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

Complete-DumplingsTaskUpdate -Context $Context -Update $Update
