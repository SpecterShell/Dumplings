param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://clearvpn.com/downloads/windows/com.macpaw.clearvpn.windows.xml'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.enclosure.url
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'Auto'
  ReadVersion = { param($Path) Import-DumplingsPlugin 'Installer.MSI'; Read-ProductVersionFromMsi -Path $Path }
}

if ($Result.NeedsMetadata) {
  try {
    # ReleaseTime
    $Result.CandidateState.ReleaseTime = $Object1.pubDate | Get-Date -AsUTC

    $ReleaseNotesObject = $Object1.description | ConvertFrom-Html
    $ReleaseNotesNode = $ReleaseNotesObject.SelectSingleNode('//div[@lang="en"]')
    if ($ReleaseNotesNode) {
      # ReleaseNotes (en-US)
      $Result.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Result.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

Complete-DumplingsTaskUpdate -Context $Context -Update $Result
