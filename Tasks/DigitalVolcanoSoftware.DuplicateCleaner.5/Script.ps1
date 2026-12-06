param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$State)

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.digitalvolcano.co.uk/dcchangelog.html' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h4[contains(text(), 'v$($State.Version.Split('.')[0..1] -join '.')')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $State.ReleaseTime = [datetime]::ParseExact(
        [regex]::Match(
          $ReleaseNotesTitleNode.InnerText,
          '(\d{1,2}(?:st|nd|rd|th)?\s+[a-zA-Z]+\s+\d{4})'
        ).Groups[1].Value,
        [string[]]@(
          "d'st' MMM yyyy", "d'st' MMMM yyyy", 'd MMM yyyy',
          "d'nd' MMM yyyy", "d'nd' MMMM yyyy", 'd MMM yyyy',
          "d'rd' MMM yyyy", "d'rd' MMMM yyyy", 'd MMM yyyy',
          "d'th' MMM yyyy", "d'th' MMMM yyyy", 'd MMM yyyy'
        ),
        (Get-Culture -Name 'en-US'),
        [System.Globalization.DateTimeStyles]::None
      ).ToString('yyyy-MM-dd')

      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h4'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $State.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($State.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://www.digitalvolcano.co.uk/download/DuplicateCleaner-Setup-5.msi'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator             = 'LastModified'
  LegacyState           = @{ ValidatorField = 'LastModified' }
  AllowRollback         = $true
  SkipOlderLastModified = $true
  ReadVersion           = { param($Path) $Path | Read-ProductVersionFromMsi }
}
if ($Result.NeedsMetadata) { Get-ReleaseNotes -State $Result.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
