param($Context)

$InstallerUrl = 'https://zdzirxwecccpyosbbomc.supabase.co/functions/v1/kivwick-download'
$RedirectedUrl = Get-RedirectedUrl -Uri $InstallerUrl
if ($RedirectedUrl -notmatch 'Kivwick-Setup-(\d+(?:\.\d+)+)\.exe') {
  throw "Failed to extract Kivwick version from redirected URL: $RedirectedUrl"
}

# Version
$Context.CurrentState.Version = $Matches[1]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerUrl
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
