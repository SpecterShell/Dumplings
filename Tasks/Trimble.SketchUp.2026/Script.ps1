param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.sketchup.com/en/download/all'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri $Object1.Links.Where({ try { $_.href.EndsWith('exe') -and $_.href.Contains('2026') } catch {} }, 'First')[0].href | Split-Uri -LeftPart 'Path'
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:-\d+)+)').Groups[1].Value.Replace('-', '.')

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  # try {
  #   # ReleaseNotesUrl
  #   $TaskUpdate.CandidateState.Locale += [ordered]@{
  #     Key   = 'ReleaseNotesUrl'
  #     Value = 'https://help.sketchup.com/release-notes'
  #   }

  #   $ReleaseNotesUrl = $Object1.Links.Where({ try { $_.href.Contains('release-notes') -and $_.href.Contains('2026') } catch {} }, 'First')[0].href
  #   $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl -UserAgent $DumplingsBrowserUserAgent
  #   if ($Object2.Content.Contains("$($TaskUpdate.CandidateState.RealVersion) Win 64-bit")) {
  #     $Object3 = $Object2 | ConvertFrom-Html
  #     $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//p[contains(text(), '$($TaskUpdate.CandidateState.RealVersion) Win 64-bit')]")

  #     # ReleaseTime
  #     $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

  #     # ReleaseNotes (en-US)
  #     $TaskUpdate.CandidateState.Locale += [ordered]@{
  #       Locale = 'en-US'
  #       Key    = 'ReleaseNotes'
  #       Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
  #     }

  #     # ReleaseNotesUrl
  #     $TaskUpdate.CandidateState.Locale += [ordered]@{
  #       Key   = 'ReleaseNotesUrl'
  #       Value = $ReleaseNotesUrl.Replace('/en/', '/')
  #     }
  #   } else {
  #     $PossibleReleaseNotesUrls = $Object2.Links.Where({ try { $_.href.Contains('release-notes') -and $_.href.Contains('2026') } catch {} })
  #     $ReleaseNotesFound = $false
  #     foreach ($PossibleReleaseNotesUrl in $PossibleReleaseNotesUrls) {
  #       $PossibleReleaseNotesUrl = Join-Uri $ReleaseNotesUrl $PossibleReleaseNotesUrl.href
  #       $Object2 = Invoke-WebRequest -Uri $PossibleReleaseNotesUrl -UserAgent $DumplingsBrowserUserAgent
  #       if ($Object2.Content.Contains("$($TaskUpdate.CandidateState.RealVersion) Win 64-bit")) {
  #         $Object3 = $Object2 | ConvertFrom-Html
  #         $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//p[contains(text(), '$($TaskUpdate.CandidateState.RealVersion) Win 64-bit')]")

  #         # ReleaseTime
  #         $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

  #         # ReleaseNotes (en-US)
  #         $TaskUpdate.CandidateState.Locale += [ordered]@{
  #           Locale = 'en-US'
  #           Key    = 'ReleaseNotes'
  #           Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
  #         }

  #         # ReleaseNotesUrl
  #         $TaskUpdate.CandidateState.Locale += [ordered]@{
  #           Key   = 'ReleaseNotesUrl'
  #           Value = $PossibleReleaseNotesUrl.Replace('/en/', '/')
  #         }

  #         $ReleaseNotesFound = $true
  #         break
  #       }
  #     }
  #     if (-not $ReleaseNotesFound) {
  #       Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
  #     }
  #   }
  # } catch {
  #   Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  # }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
