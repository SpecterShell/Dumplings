param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Global:DumplingsStorage.DMTDownloadPageUrl ($Global:DumplingsStorage.DMTDownloadPage.Where({ try { $_.href.EndsWith('.msi') -and $_.href.Contains('dmtdeviceenabler') } catch {} }).href | Sort-Object -Property { [ChunkVersion][regex]::Match($_, '(\d+(?:\.\d+)+)').Groups[1].Value } -Bottom 1)
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
