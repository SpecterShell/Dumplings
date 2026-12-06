param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.registradores.org/d2versiones/VersionesD2.htm'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Content, 'D2_2025=(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'burn'
  InstallerUrl  = 'https://www.registradores.org/d2versiones/Instalar_D2_2025.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
