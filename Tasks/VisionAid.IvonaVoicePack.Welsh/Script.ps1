param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Global:DumplingsStorage.VisionAidDownloadPage.Where({ try { $_.href.EndsWith('.exe') -and $_.href -match 'Ivona' -and $_.outerHTML -match 'Welsh' -and $_.outerHTML -notmatch 'English' } catch {} }, 'First')[0].href | ConvertTo-UnescapedUri
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
