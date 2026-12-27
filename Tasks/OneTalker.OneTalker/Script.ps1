param($Context)

$Feed = Invoke-RestMethod -Uri 'https://downloads.onetalker.org/latest.json'
$Tag = "v$($Feed.version)"
$Url = $Feed.channels.installer.windows.url | ConvertTo-UnescapedUri

# Version
$Context.CurrentState.Version = $Feed.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $Url
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  $Context.InstallerFiles[$Url] = $InstallerFile = Get-TempFile -Uri $Url

  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $Update.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

  try {
    $Release = Invoke-RestMethod -Uri "https://codeberg.org/api/v1/repos/OneTalker/OneTalker/releases/tags/$Tag"

    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      # ReleaseNotes (en-GB)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-GB'
        Key    = 'ReleaseNotes'
        Value  = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-GB)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-GB'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
