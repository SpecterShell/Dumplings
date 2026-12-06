param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.quicksurface.com/updatecheck/revodesign8.txt' | Read-ResponseContent

if ($Object1 -notmatch '^\d+(?:\|\d+)+$') {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message 'The version from the response content is invalid'
  return
}

# Version
$Context.CurrentState.Version = $Object1.Replace('|', '.').Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msi'
  InstallerUrl  = "https://www.quicksurface.com/download/revodesign/RevoDesignSetup_x64_$($Context.CurrentState.Version.Split('.')[0..2] -join '').msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
