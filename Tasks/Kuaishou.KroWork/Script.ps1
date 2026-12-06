param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://krowork.com/zh/index'

# The download button reads the installer URLs from its Astro chunk
$HeroHeaderUrl = [regex]::Match($Object1.Content, 'https://[^\s"''<>]+/HeroHeader[^\s"''<>]*\.js').Value
$Object2 = Invoke-WebRequest -Uri $HeroHeaderUrl
$Object3 = Invoke-WebRequest -Uri (Join-Uri (Split-Uri $HeroHeaderUrl -Parent) ([regex]::Match($Object2.Content, '"\./(download[^"]*\.js)"').Groups[1].Value))

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = [regex]::Match($Object3.Content, 'https://[^\s"''""]+/windows-x86_64/KroWork-\d+(?:\.\d+)+-setup\.exe').Value
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, 'KroWork-(\d+(?:\.\d+)+)-setup\.exe').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
