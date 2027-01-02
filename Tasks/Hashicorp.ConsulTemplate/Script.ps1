param($Context)

$Release = Invoke-RestMethod -Uri 'https://api.releases.hashicorp.com/v1/releases/consul-template/latest'

# Version
$Context.CurrentState.Version = $Release.version

# Installer
$X86Build = $Release.builds | Where-Object { $_.os -eq 'windows' -and $_.arch -eq '386' } | Select-Object -First 1
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $X86Build.url | ConvertTo-UnescapedUri
}
$X64Build = $Release.builds | Where-Object { $_.os -eq 'windows' -and $_.arch -eq 'amd64' } | Select-Object -First 1
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $X64Build.url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = ([datetimeoffset]$Release.timestamp_created).UtcDateTime

    $ReleaseNotes = $null
    $ReleaseNotesUrl = $Release.url_changelog
    try {
      $GitHubRelease = Invoke-GitHubApi -Uri "https://api.github.com/repos/hashicorp/consul-template/releases/tags/v$($Update.CandidateState.Version)"
      if (Test-HasMeaningfulReleaseBody -Body $GitHubRelease.body) {
        $ReleaseNotes = $GitHubRelease.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        $ReleaseNotesUrl = $GitHubRelease.html_url
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful GitHub release body for version $($Update.CandidateState.Version); falling back to CHANGELOG.md"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    if (-not $ReleaseNotes) {
      $Changelog = Invoke-RestMethod -Uri "https://raw.githubusercontent.com/hashicorp/consul-template/release/$($Update.CandidateState.Version)/CHANGELOG.md"
      $Section = [regex]::Match($Changelog, "(?ms)^#\s+$([regex]::Escape($Update.CandidateState.Version))\s*\r?\n(.*?)(?=^#\s+|\z)")
      if ($Section.Success -and -not [string]::IsNullOrWhiteSpace($Section.Groups[1].Value)) {
        $ReleaseNotes = $Section.Groups[1].Value | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    }

    if ($ReleaseNotes) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotes
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }

    if ($ReleaseNotesUrl) {
      # ReleaseNotesUrl (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
