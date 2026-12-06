param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://dl.xunlei.com/'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('XunLei') } catch {} }, 'First')[0].href, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://down.sandai.net/thunder_pc/ThunderSetup$($Context.CurrentState.Version)xl.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
