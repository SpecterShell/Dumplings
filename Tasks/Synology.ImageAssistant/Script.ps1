param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://utyautoupdate.synology.com/getUpdate/SynologyImageAssistant?os=Windows&include_beta=false&version=2' | ConvertFrom-Yaml

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.files[0].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.synology.com/api/releaseNote/findChangeLog?identify=SynologyImageAssistant&lang=en-us' | Read-ResponseContent | ConvertFrom-Json -AsHashtable

    $ReleaseNotesObject = $Object2.info.versions.''.all_versions.Where({ $_.version -eq $TaskUpdate.CandidateState.Version }, 'First')
    if ($ReleaseNotesObject) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $ReleaseNotesObject[0].publish_date | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject[0].content | ConvertFrom-Html | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object3 = Invoke-WebRequest -Uri 'https://www.synology.com/api/releaseNote/findChangeLog?identify=SynologyImageAssistant&lang=zh-cn' | Read-ResponseContent | ConvertFrom-Json -AsHashtable

    $ReleaseNotesCNObject = $Object3.info.versions.''.all_versions.Where({ $_.version -eq $TaskUpdate.CandidateState.Version }, 'First')
    if ($ReleaseNotesCNObject) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime ??= $ReleaseNotesCNObject[0].publish_date | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesCNObject[0].content | ConvertFrom-Html | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
