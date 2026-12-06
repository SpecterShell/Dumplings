param($Context)

$LastVersionParts = $Context.Status.Contains('New') ? @(2, 1, 6) : $Context.LastState.Version.Split('.')
$Object1 = Invoke-RestMethod -Uri 'https://update.spark-space.com/cgi-bin/updateinfo.cgi' -Body @{
  program    = 'MicroBreak'
  os         = 'win32'
  serialno   = '0'
  major      = $LastVersionParts[0]
  minor      = $LastVersionParts[1]
  patchlevel = $LastVersionParts[2]
}

if ($Object1.Contains('noupdate')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

$Object2 = $Object1 | ConvertFrom-StringData

# Version
$Context.CurrentState.Version = $Object2.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.downloadlink
}

# RealVersion
$Context.CurrentState.RealVersion = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
