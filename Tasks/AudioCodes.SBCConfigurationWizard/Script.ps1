param($Context)

$Object1 = Invoke-RestMethod -Uri 'http://redirect.audiocodes.com/install/sbcwizard/info.txt'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1, 'VERSION (\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://tools.audiocodes.com/install/sbcwizard/sbcwizard-setup.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
