param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://terra-1-g.djicdn.com/851d20f7b9f64838a34cd02351370894/DJI%20Terra/new_version.txt' | ConvertFrom-Csv -Delimiter ' ' -Header @('Version', 'ReleaseDate', 'InstallerUrl') | Select-Object -Last 1

# Version
$Context.CurrentState.Version = $Object1.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.InstallerUrl | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.ReleaseDate | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
