param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.fileconverterpro.at/en/'

$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'exe'
  InstallerUrl        = $Object1.Links.Where({ $_.href -and $_.href.EndsWith('/FileConverterPro.zip') }, 'First')[0].href
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = {
    param($Path, $Installer)
    $Extracted = Expand-TempArchive -Path $Path -Name 'FileConverterPro.exe' -CollisionAction Rename
    try {
      Import-DumplingsPlugin 'Installer.AdvancedInstaller'
      (Get-AdvancedInstallerMsiInfo -Path (Join-Path $Extracted 'FileConverterPro.exe') -Architecture $Installer.Architecture).DisplayVersion
    } finally {
      Remove-Item -LiteralPath $Extracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
