param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.clipstudio.net/en/dl/v4/'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Content, 'Version (\d+(?:\.\d+){2,})').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri 'https://www.clipstudio.net/gd?id=csp-install-win_v4'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
