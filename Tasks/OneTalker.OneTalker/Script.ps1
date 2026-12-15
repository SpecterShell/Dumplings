param($Context)

# Version and installer
$Page = Invoke-WebRequest -Uri 'https://onetalker.org/'
if ($Page.Content -notmatch 'href="(https://downloads\.onetalker\.org/v(\d{4}\.\d+(?:\.\d+)?)/OneTalker-installer\.msi)"') {
  throw 'OneTalker MSI link not found'
}
$Url = $Matches[1]
$Context.InstallerFiles[$Url] = $InstallerFile = Get-TempFile -Uri $Url
$Context.CurrentState.Version = $InstallerFile | Read-ProductVersionFromMsi
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Url
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
