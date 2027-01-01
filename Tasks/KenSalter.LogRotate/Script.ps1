param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://sourceforge.net/projects/logrotatewin/rss'
$Asset = $Object1.Where({ $_.title.'#cdata-section' -match '^/v(\d+(?:\.\d+)+)/logrotatewin-\1\.zip$' }, 'First')[0]

# Version
$Context.CurrentState.Version = [regex]::Match($Asset.title.'#cdata-section', '^/v(\d+(?:\.\d+)+)/').Groups[1].Value

# Installer
$InstallerUrl = $Asset.link | ConvertTo-UnescapedUri
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $InstallerUrl
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact($Asset.pubDate, 'ddd, dd MMM yyyy HH:mm:ss "UT"', (Get-Culture -Name 'en-US')) | ConvertTo-UtcDateTime -Id 'UTC'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
