param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Global:DumplingsStorage.iChemLabsPrefix $Global:DumplingsStorage.iChemLabsApps.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('ChemDoodle3D-') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.ichemlabs.com/support/version-history?product=ChemDoodle%203D' | Read-ResponseContent | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h2[contains(., '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'i' -and $Node.InnerText -match '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})') {
          # ReleaseTime
          $Context.CurrentState.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'
        } else {
          $Node
        }
      }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
