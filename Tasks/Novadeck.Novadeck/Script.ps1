param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$FeedAsset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '^latest\.yml$' -Label 'electron-updater feed'
$Feed = Invoke-WebRequest -Uri $FeedAsset.browser_download_url | Read-ResponseContent | ConvertFrom-ElectronBuilderUpdateFeed
if ([string]::IsNullOrWhiteSpace($Feed.Version)) { throw 'The electron-updater feed did not provide a version.' }
if ($Release.tag_name -ne "v$($Feed.Version)") { throw "Release tag '$($Release.tag_name)' does not match feed version '$($Feed.Version)'." }
$Context.CurrentState.Version = $Feed.Version

# Installer
$InstallerAsset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.exe$' -ExcludePattern '\.blockmap$' -Predicate { $_.name -match 'x64' -and $_.name -match 'setup' } -Label 'Windows x64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerAsset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Feed.ReleaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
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
