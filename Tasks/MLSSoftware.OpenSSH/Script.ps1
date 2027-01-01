param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://www.mls-software.com/opensshd.html').Content

# Version
$Context.CurrentState.Version = [regex]::Match($Object1, 'href="files/setupssh-([^"]+)\.exe"').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = "https://www.mls-software.com/files/setupssh-$($Context.CurrentState.Version).exe"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $ReleaseNotesMatch = [regex]::Match($Object1, '(?s)<b>OpenSSH\s+' + [regex]::Escape($Update.CandidateState.Version) + '<br\s*/?>\s*<b>([^<]+)')
    if ($ReleaseNotesMatch.Success) {
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesMatch.Groups[1].Value | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://www.mls-software.com/opensshd.html'
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
