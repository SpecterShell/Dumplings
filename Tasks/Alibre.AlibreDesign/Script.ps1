param($Context)

# The vendor publishes every build as a version-bearing object in its own download bucket.
$Listing = [xml](Invoke-WebRequest -Uri 'https://download.alibre.com/' -UseBasicParsing)

$Candidates = @(foreach ($Object in $Listing.ListBucketResult.Contents) {
  if ($Object.Key -match '^core/AlibreDesign_setup_x64_(?<version>[0-9]+(?:\.[0-9]+){3})\.exe$') {
    [pscustomobject]@{ Version = [Version] $Matches.version; Key = $Object.Key }
  }
})

# Version and installer
$Selected = @($Candidates | Sort-Object Version -Descending)[0]
$Context.CurrentState.Version = $Selected.Version.ToString()
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = 'https://download.alibre.com/' + $Selected.Key
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
