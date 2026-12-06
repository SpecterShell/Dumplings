param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$CandidateState)
  try {
    # ReleaseNotesUrl (en-US)
    $CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = 'https://cavalry.studio/docs/'
    }

    $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrl
    $ReleaseNotesUrl = Join-Uri $ReleaseNotesUrl $Object3.Links.Where({ try { $_.href.Contains($CandidateState.Version.Replace('.', '-')) } catch {} }, 'First')[0].href
    $Object4 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    # ReleaseNotesUrl (en-US)
    $CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl
    }

    $ReleaseNotesTitleNode = $Object4.SelectSingleNode("//header[contains(., '$($CandidateState.Version -replace '(\.0+)+$')')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node; $Node = $Node.NextSibling) {
        if ($Node.InnerText -match 'Release date: (\d{1,2}[a-zA-Z]+\W+[a-zA-Z]+\W+20\d{2})') {
          # ReleaseTime
          $CandidateState.ReleaseTime = [datetime]::ParseExact(
            $Matches[1],
            [string[]]@(
              "d'st' MMMM yyyy",
              "d'nd' MMMM yyyy",
              "d'rd' MMMM yyyy",
              "d'th' MMMM yyyy"
            ),
            (Get-Culture -Name 'en-US'),
            [System.Globalization.DateTimeStyles]::None
          ).ToString('yyyy-MM-dd')
        } else {
          $Node
        }
      }
      # ReleaseNotes (en-US)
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
  InstallerType = 'wix'
  InstallerUrl  = 'https://cavalry.studio/downloads/latest/Cavalry.msi'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromMsi }
  AllowRollback = $true
}
if ($DirectETagUpdate.NeedsMetadata) { Get-ReleaseNotes -CandidateState $DirectETagUpdate.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
