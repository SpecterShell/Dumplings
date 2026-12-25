param($Context)

$Object = Invoke-RestMethod -Uri 'https://gateway.ofd.cn/conversion/lconUrl/query'
$InstallerUrl = ($Object.data | Where-Object -FilterScript { $_.lconType -eq 'windows' } | Select-Object -First 1).lconUrl

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, 'suwellofdapp-(.+?)-setup\.exe').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerUrl
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = [datetimeoffset]::Parse([string]((Invoke-WebRequest -Uri $InstallerUrl -Method Head).Headers['Last-Modified'] | Select-Object -First 1), [System.Globalization.CultureInfo]::InvariantCulture).UtcDateTime
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
