param($Context)

# Installer
$Context.CurrentState.Installer += $InstallerX64EXE = [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Get-RedirectedUrl1st -Uri 'https://api.anthropic.com/api/desktop/win32/x64/exe/latest/redirect' -Method GET
  # InstallerUrl = curl -fsSA $DumplingsInternetExplorerUserAgent -w '%{redirect_url}' 'https://claude.ai/api/desktop/win32/x64/exe/latest/redirect' | Select-Object -Last 1
}
$VersionX64EXE = [regex]::Match($InstallerX64EXE.InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$Context.CurrentState.Installer += $InstallerArm64EXE = [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = Get-RedirectedUrl1st -Uri 'https://api.anthropic.com/api/desktop/win32/arm64/exe/latest/redirect' -Method GET
  # InstallerUrl = curl -fsSA $DumplingsInternetExplorerUserAgent -w '%{redirect_url}' 'https://claude.ai/api/desktop/win32/arm64/exe/latest/redirect' | Select-Object -Last 1
}
$VersionArm64EXE = [regex]::Match($InstallerArm64EXE.InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$Context.CurrentState.Installer += $InstallerX64MSIX = [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msix'
  InstallerUrl  = Get-RedirectedUrl1st -Uri 'https://api.anthropic.com/api/desktop/win32/x64/msix/latest/redirect' -Method GET
  # InstallerUrl  = curl -fsSA $DumplingsInternetExplorerUserAgent -w '%{redirect_url}' 'https://claude.ai/api/desktop/win32/x64/msix/latest/redirect' | Select-Object -Last 1
}
$VersionX64MSIX = [regex]::Match($InstallerX64MSIX.InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$Context.CurrentState.Installer += $InstallerArm64MSIX = [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'msix'
  InstallerUrl  = Get-RedirectedUrl1st -Uri 'https://api.anthropic.com/api/desktop/win32/arm64/msix/latest/redirect' -Method GET
  # InstallerUrl  = curl -fsSA $DumplingsInternetExplorerUserAgent -w '%{redirect_url}' 'https://claude.ai/api/desktop/win32/arm64/msix/latest/redirect' | Select-Object -Last 1
}
$VersionArm64MSIX = [regex]::Match($InstallerArm64MSIX.InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

if (@(@($VersionX64EXE, $VersionArm64EXE, $VersionX64MSIX, $VersionArm64MSIX) | Sort-Object -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64 EXE: $VersionX64EXE, arm64 EXE: $VersionArm64EXE, x64 MSIX: $VersionX64MSIX, arm64 MSIX: $VersionArm64MSIX"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64EXE

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
