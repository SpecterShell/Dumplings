param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://marble.kde.org/install.php'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('x64') } catch {} }, 'First')[0].href
}

$VersionMatches = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '((\d+(?:\.\d+)+)(?:-\d+)?)')

# Version
$Context.CurrentState.Version = $VersionMatches.Groups[1].Value

# RealVersion
$Context.CurrentState.RealVersion = $VersionMatches.Groups[2].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
