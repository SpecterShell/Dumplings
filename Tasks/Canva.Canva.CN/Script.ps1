param($Context)

$Prefix = 'https://desktop-release.canva.cn/'

$Object1 = Invoke-RestMethod -Uri "${Prefix}latest.yml" | ConvertFrom-Yaml

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerUrl         = Join-Uri $Prefix $Object1.files[0].url
  InstallationMetadata = [ordered]@{
    DefaultInstallLocation = '%LOCALAPPDATA%\Programs\Canva'
    Files                  = @(
      [ordered]@{
        RelativeFilePath = 'Canva可画.exe'
        FileType         = 'launch'
      }
    )
  }
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile '$PLUGINSDIR\app-32.7z' '$PLUGINSDIR\app-64.7z' | Out-Host

  $InstallerFile2 = Join-Path $InstallerFileExtracted 'app-64.7z'
  $InstallerFile2Extracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFile2Extracted}" $InstallerFile2 'Canva可画.exe' | Out-Host
  $InstallerFile3 = Join-Path $InstallerFile2Extracted 'Canva可画.exe'
  # InstallationMetadata > Files > FileSha256
  $Context.CurrentState.Installer[0].InstallationMetadata.Files[0]['FileSha256'] = (Get-FileHash -Path $InstallerFile3 -Algorithm SHA256).Hash
  Remove-Item -Path $InstallerFile2Extracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'

  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
