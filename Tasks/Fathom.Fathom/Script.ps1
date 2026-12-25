param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://electron-update.fathom.video/update/win32/0.0.0/RELEASES' | Read-ResponseContent

# Version
$Context.CurrentState.Version = [regex]::Matches($Object1, 'FathomVideo-(\d+(?:\.\d+)+)-full\.nupkg')[-1].Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = "https://electron-update.fathom.video/download/file/Fathom-$($Context.CurrentState.Version).Setup.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
