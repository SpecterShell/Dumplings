param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
if ($Release.tag_name -notmatch '^v(.+)$') {
  throw "Unexpected GitHub release tag '$($Release.tag_name)'; expected a v-prefixed tag."
}
$Context.CurrentState.Version = $Matches[1]

# Installer
$X64Assets = @($Release.assets | Where-Object { $_.name.StartsWith('Krill-') -and $_.name.EndsWith('-windows-x64.zip') })
if ($X64Assets.Count -ne 1) {
  throw "Expected one x64 Windows portable ZIP asset, found $($X64Assets.Count)."
}

$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $X64Assets[0].browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Release.body)) {
      $Document = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Notes = for ($Node = $Document.FirstChild; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'h1' -and $Node.InnerText.Trim() -eq $Release.tag_name) { continue }
        $Node
      }
      $FormattedNotes = $Notes | Get-TextContent | Format-Text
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
