param($Context)

$Prefix = 'https://tarma.com/download/'
$Object1 = Invoke-RestMethod -Uri "${Prefix}tin11.txt" | ConvertFrom-Ini

# Version
$Context.CurrentState.Version = $Object1.main.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.main.InstallerPath
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://tarma.com/support/im11/whatsnew.htm' | ConvertFrom-Html

    $ReleaseNotesNode = $Object2.SelectSingleNode("//table/tr[contains(./td[1], '$($Context.CurrentState.Version.Split('.')[0..2] -join '.')') and contains(./td[2], '$($Context.CurrentState.Version.Split('.')[3])')]")
    if ($ReleaseNotesNode) {
      $i = $ReleaseNotesNode.SelectSingleNode('./td[1]').Attributes.Contains('rowspan') ? [int]$ReleaseNotesNode.SelectSingleNode('./td[1]').Attributes['rowspan'].Value : 1
      $LineBreak = '<br/>' | ConvertFrom-Html
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesNode; $Node -and $i -gt 0; $Node = $Node.SelectSingleNode('./following-sibling::tr[1]')) { $Node.SelectSingleNode('./td[last()]'); $LineBreak; $i -= 1 }
      # ReleaseNotes (en-GB)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-GB'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-GB) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
