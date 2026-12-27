param($Context)

Import-DumplingsPlugin 'Data.ProtocolBuffers'
$Object1 = Invoke-WebRequest -Uri 'https://zoom.us/product/version' -UserAgent 'Mozilla/5.0 (ZOOM.Win 10.0 x64)' -Body @{
  productName = 'vdi'
  platform    = 'Universal'
  os          = 'Win32'
  pluginOS    = 'win'
  cv          = $Context.Status.Contains('New') ? '6.6.10' : ($Context.LastState.Version.Split('.')[0..2] -join '.')
} | ConvertFrom-ProtoBuf
$Object2 = $Object1['12'] | ConvertFrom-Json

# Version
$Context.CurrentState.Version = [regex]::Match($Object2.x64.url, '(\d+\.\d+\.\d+\.\d+)').Groups[1].Value

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'x86'
#   InstallerUrl = Join-Uri 'https://zoom.us/' $Object2.url
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri 'https://zoom.us/' $Object2.x64.url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = Join-Uri 'https://zoom.us/' $Object2.arm64.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
