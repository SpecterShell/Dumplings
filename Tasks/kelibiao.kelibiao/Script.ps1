param($Context)

# x86
$Object1 = Invoke-RestMethod -Uri 'https://kelibiao.com/downloadclient.php?type=Desktop&plat=win32'
# x64
$Object2 = Invoke-RestMethod -Uri 'https://kelibiao.com/downloadclient.php?type=Desktop&plat=win64'

if ($Object1.data.version -ne $Object2.data.version) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.data.version)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object2.data.version)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object2.data.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.data.url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.data.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
