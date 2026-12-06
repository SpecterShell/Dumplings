param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://technelysium.com.au/wp/chromaspro/'
$Link = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.outerHTML -match '\d+(?:\.\d+){2,}' -and $_.outerHTML.Contains('Pro') } catch {} }, 'First')[0]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Link.href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Link.outerHTML, '(\d+(?:\.\d+){2,})').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://technelysium.com.au/wp/chromaspro-version-history/' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[@class='entry-content']//p[contains(text(), 'Version $($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = @($ReleaseNotesTitleNode)
      $ReleaseNotesNodes += for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.InnerText -notmatch 'Version (\d+(?:\.\d+)+)'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
