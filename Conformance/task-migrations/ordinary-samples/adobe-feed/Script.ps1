# SPDX-License-Identifier: MIT
param($Context)

$Prefix = 'https://assets.proofhq.com/nativeviewer/desktop_viewer/'
$Feed = if ($Context.Config.Contains('Source')) {
  Invoke-DumplingsTaskSource
} else {
  Invoke-RestMethod -Uri "${Prefix}latest.yml" | ConvertFrom-ElectronBuilderUpdateFeed
}

$Context.CurrentState.Version = $Feed.Version
$Context.CurrentState.Installer += [ordered]@{ InstallerUrl = Join-Uri $Prefix $Feed.Files[0].Url }
$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Context.CurrentState.ReleaseTime = $Feed.ReleaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
