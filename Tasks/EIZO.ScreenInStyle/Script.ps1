param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://www.eizo.co.jp/update/ScreenInStyle.json').update_info.Where({ $_.target.os -eq 'windows' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.package.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.package.urls.en
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'ja-JP'
  InstallerUrl    = $Object1.package.urls.'ja-JP'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.package.description.en | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
