param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://www.microsoft.com/en-us/download/details.aspx?id=51604').Content | Get-EmbeddedJson -StartsFrom 'window.__DLCDetails__=' | ConvertFrom-Json
$Object2 = $Object1.dlcDetailsView.downloadFile | Where-Object -FilterScript { $_.name -match 'MUTTPackage-(\d+(?:(?:_\d+)+|(?:\.\d+)+))\.msi$' } | Sort-Object -Property { [ChunkVersion]([regex]::Match($_.name, 'MUTTPackage-(\d+(?:(?:_\d+)+|(?:\.\d+)+))').Groups[1].Value) } -Bottom 1

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.url
}

# Version
$Context.CurrentState.Version = [regex]::Match($Object2.name, 'MUTTPackage-(\d+(?:(_\d+)+|(?:\.\d+)+))').Groups[1].Value.Replace('_', '.')

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.datePublished | Get-Date | ConvertTo-UtcDateTime -Id 'UTC'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
