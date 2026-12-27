param($Context)

$Page = Invoke-WebRequest -Uri 'https://beefocus.focalhot.com/'
$Asset = Select-DumplingsAsset -Assets $Page.Links -Label 'Windows x64 setup' -Predicate { $_.href -match '^https://hk-focalhot\.oss-cn-hongkong\.aliyuncs\.com/apps/beefocus/beefocus-[\d.]+-windows-x64-setup\.exe$' }

# Version
$Context.CurrentState.Version = $Asset.href.Split('/')[-1].Split('-')[1]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Asset.href
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  # RealVersion
  $InstallerUrl = $Update.CandidateState.Installer[0].InstallerUrl
  $Context.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl
  Import-DumplingsPlugin 'Installer.Inno'
  $Update.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromInno
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
