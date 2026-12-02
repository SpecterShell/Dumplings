# abus.com publishes SKM as one versionless Digital Assets Manager link, and the version only appears
# in the Downloads label and in the ZIP's top-level folder name (SKM-DE-V4.1.1.9 (Build296)_V3). The
# DAM blob exposes an ETag and Last-Modified, so the ETag is the change signal and the version is read
# back from the nested bundle. Nothing here records Last-Modified by hand; the framework keeps it as the
# ReleaseTime fallback.
#
# NestedInstallerFiles stays in this task entry because the archive path repeats the version, and
# CheckInstallerUpdates hands ReadVersion a copy of the installer (Modules/PackageModule/Libraries/
# Networking/InstallerTracking.psm1), so the path proven from the archive cannot be written back. The
# reader below compares it against the entry that was actually extracted and fails on drift.
$this.CurrentState.Installer += [ordered]@{
  Architecture         = 'x86'
  InstallerType        = 'zip'
  NestedInstallerType  = 'burn'
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = 'SKM-DE-V4.1.1.9 (Build296)_V3/ABUS_SKM_Install.exe' })
  InstallerUrl         = 'https://assets.abus.com/dam/140683_originalFile.zip'
}

$Result = $this.CheckInstallerUpdates(@{
  Validator   = 'ETag'
  ReadVersion = {
    param($Path)

    # The ZIP is a CD image: a version-bearing folder holds ABUS_SKM_Install.exe, a multi-language
    # Readme, an unused JavaOpenSDK folder, and the application dist tree. Only the bundle is read.
    $Extracted = Expand-TempArchive -Path $Path -Name '*/ABUS_SKM_Install.exe' -CollisionAction Error
    try {
      $Bundle = Get-ChildItem -LiteralPath $Extracted -Recurse -File -Filter 'ABUS_SKM_Install.exe'
      if (@($Bundle).Count -ne 1) { throw "Expected exactly one ABUS_SKM_Install.exe in $Path, found $(@($Bundle).Count)." }
      $Version = Read-ProductVersionFromExe -Path $Bundle[0].FullName
      if ([string]::IsNullOrWhiteSpace($Version)) { throw "The nested bundle in $Path exposes no product version." }

      # Compare the archive path against the authored NestedInstallerFiles value before trusting it.
      $RelativeDirectory = (Split-Path -Path $Bundle[0].FullName.Substring($Extracted.Length) -Parent).TrimStart('\', '/').Replace('\', '/')
      $RelativeFilePath = "$RelativeDirectory/$($Bundle[0].Name)"
      if ($RelativeFilePath -ne $this.CurrentState.Installer[0].NestedInstallerFiles[0].RelativeFilePath) {
        throw "The nested path '$RelativeFilePath' does not match the authored RelativeFilePath '$($this.CurrentState.Installer[0].NestedInstallerFiles[0].RelativeFilePath)'."
      }
      $Folder = $RelativeDirectory.Split('/')[0]
      if ($Folder -notmatch [regex]::Escape($Version)) { throw "The archive folder '$Folder' does not confirm bundle version $Version." }

      # The bundle is a WiX chain (Temurin JRE, the SKM MSI, and one wrapper MSI per language), and every
      # product chain package declares the same version, so cross-check those against the bundle.
      $Chain = (Get-BurnPackageArchitectureInfo -Path $Bundle[0].FullName).Packages |
        Where-Object { $_.Package -match '^(SKM|Wrapper_)' } | ForEach-Object { $_.Version }
      if (@($Chain).Count -lt 2) { throw "The bundle in $Path exposes no SKM chain package versions to confirm $Version." }
      foreach ($ChainVersion in $Chain) {
        if ($ChainVersion -ne $Version) { throw "Chain package version $ChainVersion does not match bundle version $Version." }
      }

      $Version
    } finally {
      Remove-Item -LiteralPath $Extracted -Recurse -Force -ErrorAction SilentlyContinue
    }
  }
})
$this.CompleteInstallerUpdates($Result)
