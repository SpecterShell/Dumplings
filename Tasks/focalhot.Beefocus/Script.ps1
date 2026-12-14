param($Context)

$Page = Invoke-WebRequest -Uri 'https://beefocus.focalhot.com/'
$Asset = Select-DumplingsAsset -Assets $Page.Links -Label 'Windows x64 setup' -Predicate { $_.href -match '^https://hk-focalhot\.oss-cn-hongkong\.aliyuncs\.com/apps/beefocus/beefocus-[\d.]+-windows-x64-setup\.exe$' }

# Version
$Context.CurrentState.Version = $Asset.href.Split('/')[-1].Split('-')[1]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Asset.href
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
