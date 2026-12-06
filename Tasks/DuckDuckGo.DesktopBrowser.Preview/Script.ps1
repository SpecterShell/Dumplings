param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://staticcdn.duckduckgo.com/windows-desktop-browser/DuckDuckGo%20Preview.appinstaller' | Read-ResponseContent | ConvertFrom-Xml

# Version
$Context.CurrentState.Version = $Object1.AppInstaller.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.AppInstaller.MainBundle.Uri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
