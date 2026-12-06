param($Context)

$Prefix = 'https://updates.victronenergy.com/'
$Object1 = Invoke-RestMethod -Uri "${Prefix}SoftwareInfo.txt" | Split-LineEndings

$i = 1
$Found = $false
for ($i = 1; $i -lt $Object1.Count; $i += 10) {
  if ($Object1[$i] -eq 'VE Configuration tools') {
    $Found = $true
    break
  }
}
if (-not $Found) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message 'VE Configuration tools not found in the SoftwareInfo.txt'
  return
}

# Version
$Context.CurrentState.Version = $Object1[$i - 1].Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1[$i + 1].Trim()
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
