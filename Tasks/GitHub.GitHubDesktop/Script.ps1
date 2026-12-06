param($Context)

# Installer
$Context.CurrentState.Installer += $InstallerX64EXE = [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = Get-RedirectedUrl -Uri 'https://central.github.com/deployments/desktop/desktop/latest/win32'
}
$VersionX64EXE = [regex]::Match($InstallerX64EXE.InstallerUrl, '(\d+(?:\.\d+){2,})').Groups[1].Value

$Context.CurrentState.Installer += $InstallerX64WiX = [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = Get-RedirectedUrl -Uri 'https://central.github.com/deployments/desktop/desktop/latest/win32?format=msi'
}
$VersionX64WiX = [regex]::Match($InstallerX64WiX.InstallerUrl, '(\d+(?:\.\d+){2,})').Groups[1].Value

$Context.CurrentState.Installer += $InstallerARM64EXE = [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'exe'
  InstallerUrl  = Get-RedirectedUrl -Uri 'https://central.github.com/deployments/desktop/desktop/latest/win32-arm64'
}
$VersionARM64EXE = [regex]::Match($InstallerARM64EXE.InstallerUrl, '(\d+(?:\.\d+){2,})').Groups[1].Value

$Context.CurrentState.Installer += $InstallerARM64WiX = [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'wix'
  InstallerUrl  = Get-RedirectedUrl -Uri 'https://central.github.com/deployments/desktop/desktop/latest/win32-arm64?format=msi'
}
$VersionARM64WiX = [regex]::Match($InstallerARM64WiX.InstallerUrl, '(\d+(?:\.\d+){2,})').Groups[1].Value

if (@(@($VersionX64EXE, $VersionX64WiX, $VersionARM64EXE, $VersionARM64WiX) | Sort-Object -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Message "x64 EXE version: ${VersionX64EXE}"
  Write-DumplingsTaskLog -Context $Context -Message "x64 MSI version: ${VersionX64WiX}"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 EXE version: ${VersionARM64EXE}"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 MSI version: ${VersionARM64WiX}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionX64WiX

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object1 = Invoke-RestMethod -Uri 'https://central.github.com/deployments/desktop/desktop/changelog.json'

    $ReleaseNotesObject = $Object1.Where({ $_.version -eq $Context.CurrentState.Version }, 'First')
    if ($ReleaseNotesObject) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $ReleaseNotesObject.pub_date | Get-Date -AsUTC

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject.notes | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
