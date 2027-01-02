param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'inno'
  InstallerUrl  = 'https://streamwriter.org/en/downloads/streamwriter_setup-i386.exe'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = 'https://streamwriter.org/en/downloads/streamwriter_setup-x86_64.exe'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'LastModified'
  ReadVersion = {
    param($Path)
    Import-DumplingsPlugin 'Installer.Inno'
    Read-ProductVersionFromInno -Path $Path
  }
}
if ($Update.NeedsMetadata) {
  try {
    $Object1 = Invoke-WebRequest -Uri 'https://streamwriter.org/en/' | ConvertFrom-Html
    $ReleaseNotesNode = $Object1.SelectSingleNode("//tr[td/b[contains(text(), 'streamWriter $($Update.CandidateState.Version) released')]]/following-sibling::tr[1]/td/ul")
    if ($ReleaseNotesNode) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
