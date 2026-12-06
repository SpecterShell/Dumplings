param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://kindlepreviewer.s3.amazonaws.com/Update.xml'

# Version
$Context.CurrentState.Version = $Object1.xml.content.update.windows.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.xml.content.update.windows.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.xml.content.update.windows.notes.Where({ $_.locale -eq 'en' }, 'First')[0].'#text' | Format-Text
    }
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.xml.content.update.windows.notes.Where({ $_.locale -eq 'zh' }, 'First')[0].'#text' | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
