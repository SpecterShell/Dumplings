param($Context)

$Prefix = 'https://www.drumlinsecurity.com/javelindownloads.php'
$Object1 = Invoke-WebRequest -Uri $Prefix

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('pro') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.drumlinsecurity.com/releasenotes.php' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h4[contains(text(), 'Javelin') and contains(text(), 'Pro') and (contains(text(), '$($TaskUpdate.CandidateState.Version)') or contains(text(), '$('{0}.{1}.{2}{3}' -f $TaskUpdate.CandidateState.Version.Split('.'))'))]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact(
        [regex]::Matches($ReleaseNotesTitleNode.InnerText, '([a-zA-Z]+\W+\d{1,2}[a-zA-Z]+\W+20\d{2})')[-1].Groups[1].Value,
        [string[]]@(
          "MMMM d'st' yyyy", "MMM d'st' yyyy",
          "MMMM d'nd' yyyy", "MMM d'nd' yyyy",
          "MMMM d'rd' yyyy", "MMM d'rd' yyyy",
          "MMMM d'th' yyyy", "MMM d'th' yyyy"
        ),
        (Get-Culture -Name 'en-US'),
        [System.Globalization.DateTimeStyles]::None
      ).ToString('yyyy-MM-dd')

      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h4'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
$SkipMajorMismatch = $TaskUpdate.ShouldSubmit -and ($TaskUpdate.CandidateState.Version.Split('.')[0] -ne $Context.Config.WinGetIdentifier.Split('.')[2])
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -SkipSubmit:$SkipMajorMismatch
if ($SkipMajorMismatch) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message 'Major version update. The WinGet package needs to be updated'
}
