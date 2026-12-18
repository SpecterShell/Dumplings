param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.exe$' -Predicate { $_.name.Contains('x86_64') -and $_.name -match 'setup' } -Label 'x64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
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

    $ChangelogDocument = (Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/teng-lin/patina-iptv/HEAD/CHANGELOG.md') | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis'
    $ReleaseNotesHeading = $ChangelogDocument.SelectSingleNode("//h2[contains(., '$($Update.CandidateState.Version)')]")
    if ($ReleaseNotesHeading) {
      $ReleaseDateSlug = ($ReleaseNotesHeading.InnerText -replace '^.*-\s*(\d{4}-\d{2}-\d{2})\s*$', '$1')
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesHeading.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }

      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = "https://github.com/teng-lin/patina-iptv/blob/HEAD/CHANGELOG.md#$($Update.CandidateState.Version.Replace('.', ''))---$ReleaseDateSlug"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No CHANGELOG.md entry for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
