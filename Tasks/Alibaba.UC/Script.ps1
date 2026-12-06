param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://drive.uc.cn/api/client_version'

if (-not $Object1.data.winInstallerUrl.Contains('UCWin')) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'The installer is not a UCWin installer'
  return
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.winInstallerUrl | ConvertTo-Https
}

# Version
$Context.CurrentState.Version = [regex]::Match((Get-RedirectedUrl -Uri $Context.CurrentState.Installer[0].InstallerUrl), 'V(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
