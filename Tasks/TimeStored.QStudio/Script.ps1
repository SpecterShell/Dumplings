param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = if ($Release.tag_name -match '^(\d+)\.(\d)(\d)$') {
  "$($Matches[1]).$($Matches[2]).$($Matches[3]).0"
} else {
  $Release.tag_name -replace '^v'
}

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '^qstudio-setup\.exe$' -Label 'x64 Inno setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $VersionPattern = [regex]::Escape($Release.tag_name)
      if ($Release.body -match "(?ms)^\d{4}-\d{2}-\d{2}\s*-\s*${VersionPattern}\s+(.*?)(?=\r?\n\s*\r?\n\d{4}-\d{2}-\d{2}\s*-|\z)") {
        $Section = ($Matches[1] -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) -join "`n"
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Section | Format-Text
        }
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
