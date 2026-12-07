param($Context)

# x86
$Object1 = Invoke-RestMethod -Uri 'https://utyautoupdate.synology.com/getUpdate/SynologyDriveClient?os=windows&bits=32&include_beta=false'
$VersionX86 = [regex]::Match($Object1.installer.url, '(\d+\.\d+\.\d+-\d+)').Groups[1].Value
# x64
$Object2 = Invoke-RestMethod -Uri 'https://utyautoupdate.synology.com/getUpdate/SynologyDriveClient?os=windows&bits=64&include_beta=false'
$VersionX64 = [regex]::Match($Object2.installer.url, '(\d+\.\d+\.\d+-\d+)').Groups[1].Value

if ($VersionX86 -ne $VersionX64) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: ${VersionX86}"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${VersionX64}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'msi'
  InstallerUrl  = 'https:' + $Object1.installer.url -replace '\.exe$', '.msi' | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += $Installer = [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'nullsoft'
  InstallerUrl  = 'https:' + $Object1.installer.url -replace '\.msi$', '.exe' | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msi'
  InstallerUrl  = 'https:' + $Object2.installer.url -replace '\.exe$', '.msi' | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = 'https:' + $Object2.installer.url -replace '\.msi$', '.exe' | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object2.release_date | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = ($InstallerFile | Read-ProductVersionFromExe) -replace '-', '.'

  try {
    $Object3 = (Invoke-WebRequest -Uri 'https://www.synology.com/api/releaseNote/findChangeLog?identify=SynologyDriveClient&lang=en-us').Content | ConvertFrom-Json -AsHashtable

    $ReleaseNotesObject = $Object3.info.versions.''.all_versions.Where({ $_.version -eq $TaskUpdate.CandidateState.Version }, 'First')
    if ($ReleaseNotesObject) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime ??= $ReleaseNotesObject[0].publish_date | Get-Date -Format 'yyyy-MM-dd'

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
    $Object4 = (Invoke-WebRequest -Uri 'https://www.synology.com/api/releaseNote/findChangeLog?identify=SynologyDriveClient&lang=zh-cn').Content | ConvertFrom-Json -AsHashtable

    $ReleaseNotesCNObject = $Object4.info.versions.''.all_versions.Where({ $_.version -eq $TaskUpdate.CandidateState.Version }, 'First')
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
