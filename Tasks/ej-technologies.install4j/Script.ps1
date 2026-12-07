param($Context)

$Prefix = 'https://download.ej-technologies.com/install4j/'
$MajorVersion = [int]$Context.Config.WinGetIdentifier.Split('.')[2]
$SubmissionOptions = [ordered]@{}
if ((Invoke-WebRequest -Uri "${Prefix}updates${MajorVersion}.xml.nextAvailable" -MaximumRetryCount 0 -SkipHttpErrorCheck).StatusCode -eq 200) {
  $SubmissionOptions['WinGetIdentifier'] = $Context.Config.WinGetIdentifier -replace $MajorVersion, (++$MajorVersion)
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "Next major version ${MajorVersion} available"
}
$Object1 = Invoke-RestMethod -Uri "${Prefix}updates${MajorVersion}.xml"

# x64
$Object2 = $Object1.updateDescriptor.entry.Where({ $_.targetMediaFileId -eq '6787' }, 'First')[0]
# arm64
$Object3 = $Object1.updateDescriptor.entry.Where({ $_.targetMediaFileId -eq '8133' }, 'First')[0]

if ($Object2.newVersion -ne $Object3.newVersion) {
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object2.newVersion)"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 version: $($Object3.newVersion)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object2.newVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'x64'
  InstallerUrl    = Join-Uri $Prefix $Object2.fileName
  InstallerSha256 = $Object2.sha256sum.ToUpper()
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'arm64'
  InstallerUrl    = Join-Uri $Prefix $Object3.fileName
  InstallerSha256 = $Object3.sha256sum.ToUpper()
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = (Invoke-RestMethod -Uri 'https://www.ej-technologies.com/feeds/install4j').Where({ $_.title.Contains($TaskUpdate.CandidateState.Version) }, 'First')

    if ($Object2) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $Object2[0].pubDate | Get-Date -AsUTC

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object2[0].description | ConvertFrom-Html | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Object2[0].link
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -SubmissionOptions $SubmissionOptions
