param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://gc-updates.elgato.com/windows/spotlight-update/1.0.0/final/update.php'

# Version
$Context.CurrentState.Version = $Object1.Update.ReleaseManualUpdate.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Update.ReleaseManualUpdate.DownloadUrl64
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Object1.Update.ReleaseManualUpdate.Date, 'dd.MM.yyyy', $null).ToString('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = $Object1.Update.ReleaseManualUpdate.ReleaseNotes.LocalizedText.Where({ $_.Language -eq 'English' }, 'First')[0].Text.'#cdata-section' | ConvertFrom-Html

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object2.SelectSingleNode('/html/body') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
