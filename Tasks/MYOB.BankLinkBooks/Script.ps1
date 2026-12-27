param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://download.myob.com/BankLinkBooks.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = {
    param($Path)
    $InstallerFileExtracted = New-TempFolder
    try {
      Import-DumplingsPlugin 'Installer.Inno'
      $InstallerFile2 = Expand-InnoInstaller -Path $Path -DestinationPath $InstallerFileExtracted -Name 'BK5WIN.EXE' -CollisionAction Rename | Select-Object -First 1 -ExpandProperty 'FullName'
      Read-FileVersionFromExe -Path $InstallerFile2
    } finally {
      Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
