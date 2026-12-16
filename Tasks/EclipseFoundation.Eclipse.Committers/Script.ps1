param($Context)

$ExportEclipseVersion = Get-DumplingsTaskExport -From '#EclipseFoundation.Eclipse' -Key 'EclipseVersion'

$Context.CurrentState.Version = $ExportEclipseVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://www.eclipse.org/downloads/download.php?file=/technology/epp/downloads/release/$($Context.CurrentState.Version)/R/eclipse-committers-$($Context.CurrentState.Version)-R-win32-x86_64.zip&r=1"
}

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = "https://www.eclipse.org/downloads/download.php?file=/technology/epp/downloads/release/$($Context.CurrentState.Version)/R/eclipse-committers-$($Context.CurrentState.Version)-R-win32-aarch64.zip&r=1"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
