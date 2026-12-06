param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://cdn.insynchq.com/web/webflow/js/windows_download_links.js').Content | Get-EmbeddedJson -StartsFrom 'var windows_download_links = ' | ConvertFrom-Json

# Version
$Context.CurrentState.Version = $Object1.desktop_version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.builds
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
