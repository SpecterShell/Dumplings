param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://trials.adobe.com/AdobeProducts/APRO/Acrobat_HelpX/win32/Acrobat_DC_Web_x64_WWMUI.zip'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = {
    param($Path)
    $InstallerFileExtracted = New-TempFolder
    try {
      7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Path 'Adobe Acrobat\*.msp' | Out-Host
      $InstallerFile2 = Join-Path $InstallerFileExtracted '*.msp' | Get-Item -Force | Select-Object -First 1
      Import-DumplingsPlugin 'Installer.MSI'
      [regex]::Match((Read-MsiProperty -Path $InstallerFile2 -PatchFile -Query "SELECT Value FROM MsiPatchMetadata WHERE Property='DisplayName'"), '(\d+(\.\d+)+)').Groups[1].Value
    } finally {
      Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
