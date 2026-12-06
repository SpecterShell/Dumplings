param($Context)

$InstallerX64Url = Join-Uri 'https://www.xmind.app/xmind/downloads/' (Get-RedirectedUrl -Uri 'https://xmind.app/zen/download/win64/' | Split-Path -Leaf)
$VersionX64 = [regex]::Match($InstallerX64Url, '(\d+(?:\.\d+){2,})').Groups[1].Value

$InstallerArm64Url = Join-Uri 'https://www.xmind.app/xmind/downloads/' (Get-RedirectedUrl -Uri 'https://xmind.app/zen/download/win_arm64/' | Split-Path -Leaf)
$VersionArm64 = [regex]::Match($InstallerArm64Url, '(\d+(?:\.\d+){2,})').Groups[1].Value

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $InstallerX64Url
}
if ($VersionArm64 -eq $VersionX64) {
  $Context.CurrentState.Installer += [ordered]@{
    Architecture = 'arm64'
    InstallerUrl = $InstallerArm64Url
  }
} else {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "The version of arm64 installer ($VersionArm64) is different from x64 installer ($VersionX64). Skipped."
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
