param($Context)

$Response = Invoke-RestMethod -Uri 'https://www.jianguoyun.com/static/exe/latestVersion'
# x86
$Object1 = $Response.Where({ $_.OS -eq 'windows-lightapp-electron-x86' }, 'First')[0]
# x64
$Object2 = $Response.Where({ $_.OS -eq 'windows-lightapp-electron-x64' }, 'First')[0]
# arm64
$Object3 = $Response.Where({ $_.OS -eq 'windows-lightapp-electron-arm64' }, 'First')[0]

if ((@($Object1, $Object2, $Object3) | Sort-Object -Property 'exVer' -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.exVer)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object2.exVer)"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 version: $($Object3.exVer)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object2.exVer

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.exUrl
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.exUrl
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object3.exUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
