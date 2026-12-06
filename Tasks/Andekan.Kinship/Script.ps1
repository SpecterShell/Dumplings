param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://app.kinship.io/api/download/addin/assets?version=release'
# EXE
$Object2 = $Object1.Where({ $_.fileName -match 'KinshipSetup' -and $_.extension -eq 'exe' }, 'First')[0]
# MSI
$Object3 = $Object1.Where({ $_.fileName -match 'KinshipInstaller' -and $_.extension -eq 'msi' }, 'First')[0]

if ($Object2.version -ne $Object3.version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: EXE: $($Object2.version), MSI: $($Object3.version)"
  return
}

# Version
$Context.CurrentState.Version = $Object2.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType   = 'inno'
  InstallerUrl    = "https://app.kinship.io/download/$($Object2.name)"
  InstallerSha256 = $Object2.SHA256
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'msi'
  InstallerUrl  = "https://app.kinship.io/download/$($Object3.name)"
  # InstallerSha256 = $Object3.SHA256
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.date.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
