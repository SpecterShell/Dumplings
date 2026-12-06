param($Context)

# Inno
$Object1 = Invoke-RestMethod -Uri 'https://assets.alfaview.com/stable/win/version.info'
# WiX
$Object2 = Invoke-RestMethod -Uri 'https://assets.alfaview.com/stable/win/msi_version.info'

if ($Object1.versions[0].version -ne $Object2.versions[0].version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: Inno: $($Object1.versions[0].version), WiX: $($Object2.versions[0].version)"
  return
}

# Version
$Context.CurrentState.Version = $Object1.versions[0].version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'inno'
  InstallerUrl  = Join-Uri 'https://assets.alfaview.com/stable/win/' $Object1.versions[0].download_url
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = Join-Uri 'https://assets.alfaview.com/stable/win/' $Object2.versions[0].download_url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.versions[0].'build-date' | Get-Date | ConvertTo-UtcDateTime -Id 'UTC'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://support.alfaview.com/en/release-notes/' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//*[contains(@id, '$($Context.CurrentState.Version.Replace('.', '-'))')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotesUrl
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = 'https://support.alfaview.com/release-notes/' + '#' + $ReleaseNotesTitleNode.Attributes['id'].Value
      }

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::figure[1]//tr').ForEach({ "[$($_.SelectSingleNode('./td[1]') | Get-TextContent)] $($_.SelectSingleNode('./td[2]') | Get-TextContent)" }) | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
