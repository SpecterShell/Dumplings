param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://download-center.pcon-solutions.com/index.php?rest_route=/wp/v2/posts/1082'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.title.rendered, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://downloads.pcon-solutions.com/pCon/plannerPlugins/Acoustics/$($Context.CurrentState.Version)/X3G-Acoustics_$($Context.CurrentState.Version)_setup.zip"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = "https://docs.pcon-solutions.com/pCon/plannerPlugins/Acoustics/$($Context.CurrentState.Version)/X3G-Acoustics_Sales-Features_$($Context.CurrentState.Version.Split('.')[0..1] -join '.')_en.pdf"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  foreach ($Installer in $Context.CurrentState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    $InstallerFileExtracted = New-TempFolder
    7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'pCon.planner_Plugin_Acoustics.exe' | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted 'pCon.planner_Plugin_Acoustics.exe'
    $InstallerInfo = Get-InstallShieldMsiInfo -Path $InstallerFile2 -Name 'pCon.planner Plugin - Acoustics.msi'
    # RealVersion
    $Context.CurrentState.RealVersion = $InstallerInfo.DisplayVersion
    Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
