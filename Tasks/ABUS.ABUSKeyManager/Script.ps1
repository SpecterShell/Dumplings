$this.CurrentState.Installer += [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'burn'
  InstallerUrl        = 'https://assets.abus.com/dam/140683_originalFile.zip'
}

$Result = $this.CheckInstallerUpdates(@{
  Validator   = 'ETag'
  ReadVersion = {
    param($Path)

    $Extracted = Expand-TempArchive -Path $Path -Name '*/ABUS_SKM_Install.exe' -CollisionAction Error
    try {
      $Bundle = Get-ChildItem -LiteralPath $Extracted -Recurse -File -Filter 'ABUS_SKM_Install.exe'
      Read-ProductVersionFromExe -Path $Bundle[0].FullName
    } finally {
      Remove-Item -LiteralPath $Extracted -Recurse -Force -ErrorAction SilentlyContinue
    }
  }
})
$this.CompleteInstallerUpdates($Result)
