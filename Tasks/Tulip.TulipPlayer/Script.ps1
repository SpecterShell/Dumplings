param($Context)

$Prefix = 'https://download.tulip.co/releases/prod/win/'

Import-DumplingsPlugin 'Source.SquirrelReleases'
$Object1 = Invoke-WebRequest -Uri "${Prefix}RELEASES" | Read-ResponseContent | ConvertFrom-SquirrelReleases | Where-Object -FilterScript { -not $_.IsDelta } | Sort-Object -Property { [ChunkVersion]$_.Version } -Bottom 1

# Version
$Context.CurrentState.Version = $Object1.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'exe'
  InstallerUrl  = Join-Uri $Prefix 'Tulip Player Setup.exe'
}
$Context.CurrentState.Installer += $Installer = [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = Join-Uri $Prefix 'Tulip Player Setup.msi'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://support.tulip.co/docs/tulip-player-releases'
    }

    $Object2 = Invoke-RestMethod -Uri 'https://support.tulip.co/api/document/get-article-data?is-category=true&articleId=73ae0d94-f47d-457a-b59b-85f17ac1a291&x-versiontype=Knowledgebase'
    if ($ReleaseNotesUrlObject = $Object2.result.articleData.articleIndex.children.Where({ $_.title.Contains($TaskUpdate.CandidateState.Version) }, 'First')) {
      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = "https://support.tulip.co/docs/$($ReleaseNotesUrlObject[0].slug)"
      }

      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $ReleaseNotesUrlObject[0].lastPublishedDate.ToUniversalTime()

      $Object3 = Invoke-RestMethod -Uri "https://support.tulip.co/api/document/get-article-data?articleId=$($ReleaseNotesUrlObject[0].id)&x-versiontype=Knowledgebase"

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object3.result.articleData.articleContentForSsr | ConvertFrom-Html | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl (en-US) and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
