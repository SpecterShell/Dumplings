param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://updates.bravesoftware.com/service/update2' -Method Post -Body @"
<?xml version="1.0" encoding="UTF-8"?>
<request protocol="3.0" updaterversion="1.3.361.137" ismachine="0" sessionid="{$((New-Guid).Guid)}" testsource="auto" requestid="{$((New-Guid).Guid)}">
    <os platform="win" version="10" sp="" arch="x64" />
    <app appid="{B131C935-9BE6-41DA-9599-1F776BEB8019}" version="" nextversion="" lang="" brand="" client="">
        <updatecheck />
    </app>
</request>
"@

# Version
$Context.CurrentState.Version = $Object1.response.app.updatecheck.manifest.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Scope                = 'user'
  InstallerUrl         = $Object1.response.app.updatecheck.urls.url.Where({ $_.codebase.Contains('//updates-cdn.bravesoftware.com/') }, 'First')[0].codebase + $Object1.response.app.updatecheck.manifest.packages.package.name
  InstallationMetadata = [ordered]@{
    DefaultInstallLocation = "%LOCALAPPDATA%\BraveSoftware\Update\$($Context.CurrentState.Version)"
    Files                  = @(
      [ordered]@{
        RelativeFilePath = 'BraveUpdate.exe'
      }
    )
  }
}
$Context.CurrentState.Installer += [ordered]@{
  Scope                = 'machine'
  InstallerUrl         = $Object1.response.app.updatecheck.urls.url.Where({ $_.codebase.Contains('//updates-cdn.bravesoftware.com/') }, 'First')[0].codebase + $Object1.response.app.updatecheck.manifest.packages.package.name
  InstallationMetadata = [ordered]@{
    DefaultInstallLocation = "%ProgramFiles(x86)%\BraveSoftware\Update\$($Context.CurrentState.Version)"
    Files                  = @(
      [ordered]@{
        RelativeFilePath = 'BraveUpdate.exe'
      }
    )
  }
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl | Rename-Item -NewName { "${_}.exe" } -PassThru | Select-Object -ExpandProperty 'FullName'
  Import-DumplingsPlugin 'Installer.ChromiumSetup'
  $ChromiumSetupInfo = Get-ChromiumSetupInfo -Path $InstallerFile
  if ($ChromiumSetupInfo.Variant -cne 'Omaha') { throw "Unexpected Brave Updater installer variant: $($ChromiumSetupInfo.Variant)" }
  $InstallerFileExtracted = New-TempFolder
  try {
    $BraveUpdateFiles = @(Expand-ChromiumSetupInstaller -Path $InstallerFile -DestinationPath $InstallerFileExtracted -Name 'BraveUpdate.exe' -CollisionAction Rename)
    if ($BraveUpdateFiles.Count -ne 1) { throw "Expected one BraveUpdate.exe payload, but extracted $($BraveUpdateFiles.Count)" }
    $FileSha256 = (Get-FileHash -LiteralPath $BraveUpdateFiles[0].FullName -Algorithm SHA256).Hash
  } finally {
    Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
  }
  # InstallationMetadata > Files > FileSha256
  $TaskUpdate.CandidateState.Installer | ForEach-Object -Process { $_.InstallationMetadata.Files[0]['FileSha256'] = $FileSha256 }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
