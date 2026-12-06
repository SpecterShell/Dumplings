param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://update.googleapis.com/service/update2' -Method Post -Body @'
<?xml version="1.0" encoding="UTF-8"?>
<request protocol="3.0" ismachine="0">
  <hw sse3="1" />
  <os platform="win" version="10.0.22000" />
  <app appid="{44fc7fe2-65ce-487c-93f4-edee46eeaaab}">
    <updatecheck />
  </app>
</request>
'@

# Version
$Context.CurrentState.Version = $Object1.response.app.updatecheck.manifest.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Scope                = 'user'
  InstallerUrl         = ($Object1.response.app.updatecheck.urls.url.codebase | Select-String -Pattern 'https://dl.google.com' -Raw -SimpleMatch) + $Object1.response.app.updatecheck.manifest.packages.package.name
  InstallationMetadata = [ordered]@{
    DefaultInstallLocation = "%LOCALAPPDATA%\Google\GoogleUpdater\$($Context.CurrentState.Version)"
    Files                  = @(
      [ordered]@{
        RelativeFilePath = 'updater.exe'
      }
    )
  }
}
$Context.CurrentState.Installer += [ordered]@{
  Scope                = 'machine'
  InstallerUrl         = ($Object1.response.app.updatecheck.urls.url.codebase | Select-String -Pattern 'https://dl.google.com' -Raw -SimpleMatch) + $Object1.response.app.updatecheck.manifest.packages.package.name
  InstallationMetadata = [ordered]@{
    DefaultInstallLocation = "%ProgramFiles(x86)%\Google\GoogleUpdater\$($Context.CurrentState.Version)"
    Files                  = @(
      [ordered]@{
        RelativeFilePath = 'updater.exe'
      }
    )
  }
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'updater.7z' | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted 'updater.7z'
  $InstallerFile2Extracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFile2Extracted}" $InstallerFile2 'bin\updater.exe' | Out-Host
  $InstallerFile3 = Join-Path $InstallerFile2Extracted 'updater.exe'
  # InstallationMetadata > Files > FileSha256
  $Context.CurrentState.Installer.ForEach({ $_.InstallationMetadata.Files[0]['FileSha256'] = (Get-FileHash -Path $InstallerFile3 -Algorithm SHA256).Hash })
  Remove-Item -Path $InstallerFile2Extracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
