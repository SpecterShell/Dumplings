param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://www.tenable.com/downloads/api/v2/pages/nessus').Content | ConvertFrom-Json -AsHashtable
$Object2 = $Object1.releases[$Object1.releases.latest.Keys.Where({ $_.StartsWith('Nessus') }, 'First')[0]]
# x86
# $Object3 = $Object2.Where({ $_.os -eq 'Windows' -and $_.arch -eq 'i386' -and -not $_.file_url.Contains('latest') }, 'First')[0]
# x64
$Object4 = $Object2.Where({ $_.os -eq 'Windows' -and $_.arch -eq 'x86_64' -and -not $_.file_url.Contains('latest') }, 'First')[0]

# if ($Object3.version -ne $Object4.version) {
#   Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object3.version)"
#   Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object4.version)"
#   throw 'Inconsistent versions detected'
# }

# Version
$Context.CurrentState.Version = $Object4.version

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'x86'
#   InstallerUrl = $Object3.file_url
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object4.file_url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object4.product_release_date.ToUniversalTime()

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://docs.tenable.com/release-notes/Content/nessus/nessus.htm'
    }

    $ReleaseNotesUrl = "https://docs.tenable.com/release-notes/Content/nessus/$($TaskUpdate.CandidateState.ReleaseTime.Year).htm"
    $Object5 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html
    $ReleaseNotesTitleNode = $Object5.SelectSingleNode("//h2[contains(., 'Tenable Nessus $($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl
      }

      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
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
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
