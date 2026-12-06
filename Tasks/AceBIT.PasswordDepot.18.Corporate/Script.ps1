param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://www.password-depot.de/download/pdepot18.info').versioninfo.version.Where({ $_.edition -eq 'CORPORATE' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.number

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri 'https://www.password-depot.de/download/v18/' $Object1.setupfile
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.password-depot.de/en/resources/whats-new.htm' | ConvertFrom-Html

    $ReleaseNotesNode = $Object2.SelectSingleNode("//details[@class='vh-release' and contains(./summary[@class='vh-release-summary'], '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesNode) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('.//div[@class="vh-release-body"]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
