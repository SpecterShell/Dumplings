param($Context)

$LastVersionParts = $Context.Status.Contains('New') ? @(4, 2, 3) : $Context.LastState.Version.Split('.')
$Object1 = Invoke-RestMethod -Uri 'https://update.ideamapper.com/cgi-bin/updateinfo.cgi' -Body @{
  program    = 'IdeaMapperHigherEd'
  os         = 'win32'
  serialno   = '0'
  major      = $LastVersionParts[0]
  minor      = $LastVersionParts[1]
  patchlevel = $LastVersionParts[2]
}

if ($Object1.Contains('noupdate')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

$Object2 = $Object1 | ConvertFrom-StringData

# Version
$Context.CurrentState.Version = $Object2.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.downloadlink
}

# RealVersion
$Context.CurrentState.RealVersion = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {

  try {
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://support.biosilico.com/portal/kb/ideamapper/release-notes'
    }

    $Object2 = Invoke-RestMethod -Uri 'https://support.biosilico.com/portal/api/kbArticles?portalId=edbsn50c65f988ca4437840400b8dcfac069b5190e5a2a1bb325e871ce212bb92e126&categoryId=125023000000188440&includeChildCategoryArticles=false&locale=en'
    if ($ReleaseNotesUrlObject = $Object2.data.Where({ $_.title.Contains($Context.CurrentState.RealVersion) }, 'First')) {
      # ReleaseNotesUrl (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrlObject[0].webUrl.Replace('/en/', '/')
      }

      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $ReleaseNotesUrlObject[0].modifiedTime.ToUniversalTime()

      $Object3 = Invoke-RestMethod -Uri "https://support.biosilico.com/portal/api/kbArticles/articleByPermalink?portalId=edbsn50c65f988ca4437840400b8dcfac069b5190e5a2a1bb325e871ce212bb92e126&permalink=$($ReleaseNotesUrlObject[0].permalink)"
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object3.answer | ConvertFrom-Html | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl (en-US) and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
