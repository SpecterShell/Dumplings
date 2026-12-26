param($Context)

$Version = ([string](Invoke-RestMethod -Uri 'https://riot-optimizer.com/_latest-version')).Trim()
if ($Version -notmatch '^(\d+\.\d+)(?:\.\d+)*$') {
  throw "Unexpected RIOT version: $Version"
}
$Series = $Matches[1]

# Version
$Context.CurrentState.Version = $Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = "https://downloads.riot-optimizer.com/$Series/RIOT-$Version-setup.exe"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    $Changelog = Invoke-RestMethod -Uri 'https://riot-optimizer.com/_gui-changelog'
    $Entry = @($Changelog).Where({ $_.version -eq $Update.CandidateState.Version }, 'First')[0]

    if ($Entry) {
      if ($Entry.date) {
        # ReleaseTime
        $Update.CandidateState.ReleaseTime = [datetime]::ParseExact([string]$Entry.date, 'yyyy-MM-dd', [cultureinfo]::InvariantCulture)
      }

      if ($Entry.url) {
        # ReleaseNotesUrl (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = [string]$Entry.url
        }
      }

      if ($Entry.changelog) {
        $NotesBody = ([string]$Entry.changelog) -replace '^\s*\d{1,2}\s+[A-Za-z]+\s+\d{4}\s*\r?\n+', ''
        $ReleaseNotes = $NotesBody | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        if ($ReleaseNotes) {
          # ReleaseNotes (en-US)
          $Update.CandidateState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotes
          }
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
      }
    } else {
      # ReleaseNotesUrl (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = 'https://riot-optimizer.com/changelog/'
      }
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No changelog entry for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
