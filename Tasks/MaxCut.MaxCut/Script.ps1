param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$CandidateState)
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://knowledge.maxcutsoftware.com/help/maxcut-release-history' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h2[contains(text(), 'Version $($CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $CandidateState.ReleaseTime = [datetime]::ParseExact(
        [regex]::Match($ReleaseNotesTitleNode.InnerText, '(\d+[a-zA-Z]*\W+[a-zA-Z]+\W+20\d{2})').Groups[1].Value,
        [string[]]@(
          "d'st' MMMM yyyy", 'd MMMM yyyy',
          "d'nd' MMMM yyyy", 'd MMMM yyyy',
          "d'rd' MMMM yyyy", 'd MMMM yyyy',
          "d'th' MMMM yyyy", 'd MMMM yyyy'
        ),
        (Get-Culture -Name 'en-US'),
        [System.Globalization.DateTimeStyles]::None
      ).ToString('yyyy-MM-dd')

      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and -not ($Node.Name -eq 'h2' -and $Node.InnerText -match 'version'); $Node = $Node.NextSibling) { $Node }
      $CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://s3.amazonaws.com/download.maxcutsofware.com/maxcutsetup.exe'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromExe }
  AllowRollback = $true
}
if ($DirectETagUpdate.NeedsMetadata) { Get-ReleaseNotes -CandidateState $DirectETagUpdate.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
