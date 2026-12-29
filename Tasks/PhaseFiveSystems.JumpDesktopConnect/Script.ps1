param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = 'https://mirror.jumpdesktop.com/downloads/connect/JumpDesktopConnect.exe'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator           = 'ETag'
  ReadVersion         = {
    param($Path, $Installer)
    Import-DumplingsPlugin 'Task.InstallerCommands'
    Read-ProductVersionFromExe -Path $Path
  }
  ResolveInstallerUrl = {
    param($Version, $RealVersion, $Installer, $Path)
    $ArchiveUrl = "https://mirror.jumpdesktop.com/downloads/connect/JumpDesktopConnect-$($Version -replace '\.0$', '').exe"
    try {
      $null = Invoke-WebRequest -Method Head -Uri $ArchiveUrl -UseBasicParsing -ErrorAction Stop
      return $ArchiveUrl
    } catch {
      if ($_.Exception.Response.StatusCode.value__ -in @(404, 410)) {
        return $null
      }
      throw
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
