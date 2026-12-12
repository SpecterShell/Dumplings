param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = Get-RedirectedUrl -Uri 'https://sguapi.gatherio.net/downloads/PageBench/latest'
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, 'PageBench-Setup-(\d+(?:\.\d+)+)\.exe').Groups[1].Value
if ([string]::IsNullOrWhiteSpace($Context.CurrentState.Version)) {
  throw "No PageBench version in the resolved installer URL $($Context.CurrentState.Installer[0].InstallerUrl)"
}

# No metadata enrichment: the publisher publishes no release date, changelog or release notes,
# and the download host returns no Last-Modified header.
$Update = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
