param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://sourceforge.net/projects/kpcli/rss?path=/'
$Assets = @($Object1 | Where-Object { $_.title.'#cdata-section' -match '^/kpcli-(\d+(?:\.\d+)+)\.exe$' })

# Version
$Context.CurrentState.Version = [regex]::Match($Assets[0].title.'#cdata-section', '^/kpcli-(\d+(?:\.\d+)+)\.exe$').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'portable'
  InstallerUrl  = $Assets[0].link | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = [datetime]::ParseExact($Assets[0].pubDate, 'ddd, dd MMM yyyy HH:mm:ss "UT"', (Get-Culture -Name 'en-US')) | ConvertTo-UtcDateTime -Id 'UTC'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
