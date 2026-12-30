param($Context)

$IndexPage = Invoke-WebRequest -Uri 'https://packages.icinga.com/windows/'

# Version
$Context.CurrentState.Version = ([regex]::Matches($IndexPage.Content, 'Icinga2-v(\d+(?:\.\d+)+)-x86_64\.msi') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique | Sort-Object { [version]$_ } | Select-Object -Last 1)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  Scope         = 'machine'
  InstallerUrl  = "https://packages.icinga.com/windows/Icinga2-v$($Context.CurrentState.Version)-x86_64.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'wix'
  Scope         = 'machine'
  InstallerUrl  = "https://packages.icinga.com/windows/Icinga2-v$($Context.CurrentState.Version)-x86.msi"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    $Release = Invoke-GitHubApi -Uri "https://api.github.com/repos/Icinga/icinga2/releases/tags/v$($Update.CandidateState.Version)"

    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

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
