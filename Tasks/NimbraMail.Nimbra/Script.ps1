param($Context)

# Newest non-prerelease that actually publishes a Windows x64 setup asset; a version tag
# can appear before its Windows build uploads, so releases/latest may not carry the installer yet.
$Releases = Invoke-GitHubApi -Uri 'https://api.github.com/repos/nimbra-mail/desktop/releases'
$Release = $Releases | Where-Object { -not $_.prerelease -and $_.assets.name -match '^Nimbra-Setup-\d.*\.exe$' } | Sort-Object -Property { [ChunkVersion]($_.tag_name) } -Bottom 1

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$SetupX64 = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name -match '^Nimbra-Setup-\d' } -Label 'Windows x64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $SetupX64.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesObject = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotes = $ReleaseNotesObject | Get-TextContent | Format-Text
      if ($ReleaseNotes.Length -gt 10000) {
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -eq 'h3' -and $Node.InnerText.Trim() -eq 'Fixed') { break }
          $Node
        }
        $ReleaseNotes = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotes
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
