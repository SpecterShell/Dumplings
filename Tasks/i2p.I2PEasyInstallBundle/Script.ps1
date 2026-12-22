param($Context)

$Versions = [regex]::Matches((Invoke-WebRequest -Uri 'https://mirror.stormycloud.org/').Content, 'href="(\d+(?:\.\d+)+)/"') |
  ForEach-Object { $_.Groups[1].Value } |
  Sort-Object -Property { [ChunkVersion]$_ } -Descending |
  Select-Object -First 8

$Version = $null
$FileName = $null
foreach ($CandidateVersion in $Versions) {
  $FileMatch = [regex]::Match((Invoke-WebRequest -Uri "https://mirror.stormycloud.org/$CandidateVersion/").Content, 'href="(I2P-(?:Windows-)?Easy-Install-Bundle(?:-[\d.]+)?\.exe)"')
  if ($FileMatch.Success) {
    $Version = $CandidateVersion
    $FileName = $FileMatch.Groups[1].Value
    break
  }
}

# Version
$Context.CurrentState.Version = $Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = "https://files.i2p.net/$Version/$FileName"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
