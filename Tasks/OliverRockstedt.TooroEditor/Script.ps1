param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^release-'

# Installer
$Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.zip') -and $_.name.Contains('msi') -and $_.name.Contains('x86_64') -and $_.name.Contains('windows') } -Label 'Windows x64 MSI archive'
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'wix'
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = $Asset.name -replace '-windows\.msi\.zip$', '.msi' })
  InstallerUrl         = $Asset.browser_download_url | ConvertTo-UnescapedUri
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

    $ReleaseNotesDocument = Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/sourcebox/tooro-editor/HEAD/CHANGELOG.md' | Read-ResponseContent | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
    $ReleaseNotesHeading = $ReleaseNotesDocument.SelectSingleNode("//h2[contains(., '$($Update.CandidateState.Version)')]")
    if ($ReleaseNotesHeading) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesHeading.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
      $Anchor = $ReleaseNotesHeading.InnerText.Trim().ToLowerInvariant() -replace '[^\w\s-]', '' -replace '\s', '-'
      # ReleaseNotesUrl (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = "https://github.com/sourcebox/tooro-editor/blob/HEAD/CHANGELOG.md#$Anchor"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
