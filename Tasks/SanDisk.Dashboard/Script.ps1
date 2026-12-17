param($Context)

$ExportDashboard = Get-DumplingsTaskExport -From '#SanDisk.Dashboard' -Key 'Dashboard'

function Get-ReleaseTime {
  param([Collections.IDictionary]$State)
  try {
    if (($null -ne $ExportDashboard) -and $ExportDashboard.Contains($State.Version)) {
      # ReleaseTime
      $State.ReleaseTime = $ExportDashboard[$State.Version].ReleaseTime | Get-Date -Format 'yyyy-MM-dd'
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($State.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://sddashboarddownloads.sandisk.com/wdDashboard/DashboardSetupSA.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = {
    param($Path)
    $InstallerFileExtracted = New-TempFolder
    try {
      7z.exe e -aoa -ba -bd -y '-t#' -o"${InstallerFileExtracted}" $Path '2.DashboardInstallerSA.exe' | Out-Host
      $InstallerFile2 = Join-Path $InstallerFileExtracted '2.DashboardInstallerSA.exe'
      [regex]::Match(
        (powershell.exe -NoProfile -Command "[System.IO.StreamReader]::new([System.Reflection.Assembly]::LoadFile('$InstallerFile2').GetManifestResourceStream('Installer.Resources.dashboard_version.h')).ReadToEnd()"),
        'DASHBOARD_VERSION\s+"([\d\.]+)"'
      ).Groups[1].Value
    } finally {
      Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
    }
  }
}
if ($Result.NeedsMetadata) { Get-ReleaseTime -State $Result.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
