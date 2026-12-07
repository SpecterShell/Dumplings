param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.hin.ch/de/info/download.cfm'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://support.hin.ch/de/thema/hin-client/release-notes.cfm' | ConvertFrom-Html

    if ($ReleaseNotesDETitleNode = $Object2.SelectSingleNode("//article/section[./div[1]/h2[contains(text(), '$($TaskUpdate.CandidateState.Version)')]]")) {
      if (($ReleaseTimeDENode = $ReleaseNotesDETitleNode.SelectSingleNode('.//p[contains(., "Release Datum")]')) -and $ReleaseTimeDENode.InnerText -match '(\d{1,2}\.\d{1,2}\.20\d{2})') {
        # ReleaseTime
        $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact($Matches[1], 'dd.MM.yyyy', $null).ToString('yyyy-MM-dd')

        # ReleaseNotes (de-CH)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'de-CH'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseTimeDENode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
        }
      } else {
        # ReleaseNotes (de-CH)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'de-CH'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesDETitleNode.SelectSingleNode('./div[last()]') | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (de-CH) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object3 = Invoke-WebRequest -Uri 'https://support.hin.ch/fr/thema/hin-client/notes-de-release.cfm' | ConvertFrom-Html

    if ($ReleaseNotesFRTitleNode = $Object3.SelectSingleNode("//article/section[./div[1]/h2[contains(text(), '$($TaskUpdate.CandidateState.Version)')]]")) {
      if (($ReleaseTimeFRNode = $ReleaseNotesFRTitleNode.SelectSingleNode('.//p[contains(., "Date de release")]')) -and $ReleaseTimeFRNode.InnerText -match '(\d{1,2}\.\d{1,2}\.20\d{2})') {
        # ReleaseTime
        $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact($Matches[1], 'dd.MM.yyyy', $null).ToString('yyyy-MM-dd')

        # ReleaseNotes (fr-CH)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'fr-CH'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseTimeFRNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
        }
      } else {
        # ReleaseNotes (fr-CH)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'fr-CH'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesFRTitleNode.SelectSingleNode('./div[last()]') | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (fr-CH) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object4 = Invoke-WebRequest -Uri 'https://support.hin.ch/it/thema/hin-client/note-di-rilascio.cfm' | ConvertFrom-Html

    if ($ReleaseNotesITTitleNode = $Object4.SelectSingleNode("//article/section[./div[1]/h2[contains(text(), '$($TaskUpdate.CandidateState.Version)')]]")) {
      if (($ReleaseTimeITNode = $ReleaseNotesITTitleNode.SelectSingleNode('.//p[contains(., "Data di rilascio")]')) -and $ReleaseTimeITNode.InnerText -match '(\d{1,2}\.\d{1,2}\.20\d{2})') {
        # ReleaseTime
        $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact($Matches[1], 'dd.MM.yyyy', $null).ToString('yyyy-MM-dd')

        # ReleaseNotes (it-CH)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'it-CH'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseTimeITNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
        }
      } else {
        # ReleaseNotes (it-CH)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'it-CH'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesITTitleNode.SelectSingleNode('./div[last()]') | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (it-CH) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
