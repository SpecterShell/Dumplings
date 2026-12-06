param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  # InstallerUrl = Get-RedirectedUrl -Uri 'https://download.quark.cn/download/quarkpc?platform=pc&ch=pcquark@app_downloader_fail'
  InstallerUrl = Get-RedirectedUrl -Uri 'https://download.quark.cn/download/quarkpc?platform=pc&ch=pcquark@homepage_oficial'
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, 'V(\d+\.\d+\.\d+\.\d+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
