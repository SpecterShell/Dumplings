param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://sr-releases.thelevel.ai/versions/sorted'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.items[0].id, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = "https://sr-releases.thelevel.ai/download/flavor/default/$($Context.CurrentState.Version)/windows_64?filetype=.msi&installerType=systemWide"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.items[0].assets.Where({ $_.filetype -eq '.msi' -and $_.platform -eq 'windows_64' -and $_.name -match 'SystemWide' }, 'First')[0].updatedAt.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
