param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://services.intralinks.com/ILClient/autoupdate/manifest.xml').UpdateData.Application_Hierarchy.ApplicationInfo.Where({ $_.ApplicationType -eq 'WORKBENCH' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.UpdateVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.UpdateSourceUrlMSI
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://services.intralinks.com/ILClient/autoupdate/releaseNotes_ILC-WSB.xml' | Read-ResponseContent | ConvertFrom-Xml
    if ($ReleaseNotesObject = $Object2.ReleaseNotes.Releases.Release.Where({ $_.Version -eq $Context.CurrentState.Version }, 'First')) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject[0].Notes.Where({ $_.Locale -eq 'en-US' }, 'First')[0].Note | ConvertTo-UnorderedList | Format-Text
      }

      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject[0].Notes.Where({ $_.Locale -eq 'zh-CHS' }, 'First')[0].Note | ConvertTo-UnorderedList | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
