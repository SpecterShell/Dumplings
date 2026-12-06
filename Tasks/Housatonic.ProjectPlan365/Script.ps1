param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.projectplan365.com/PP365_WIN_INSTALLER_LIVE.txt'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Split(',')[0].Trim()
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
