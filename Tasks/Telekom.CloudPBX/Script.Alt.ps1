param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://client-upgrade-a.wbx2.com/client-upgrade/api/v1/webexteamsdesktop/upgrade/@me?channel=gold&model=win-64&partnerOrgId=06441d92-d70e-4d07-9628-f717f39a59a9&r=AC805C72-1377-4FE6-B272-1FB4417B50B7'

# Version
$Context.CurrentState.Version = $Object1.manifest.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.manifest.manualInstallPackageLocation
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://cpbx-hilfe.deutschland-lan.de/de/grundlagen/produktneuerungen' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//table/tbody/tr/td[4]/p[contains(., '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (de)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'de'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (de) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
