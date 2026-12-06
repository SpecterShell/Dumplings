param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://secure.logmein.com/versioncheck_hamachi.asp?os=win64&majorosver=10&minorosver=0&buildosver=22000' | ConvertFrom-StringData -Delimiter ':'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.package | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Object1.details.Split(',')[2].Trim(), 'MM/dd/yyyy', $null).Tostring('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://support.goto.com/hamachi/help/whats-new-in-hamachi' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h2[contains(text(), '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
