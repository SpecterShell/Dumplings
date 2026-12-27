param($Context)

# CardioView has no public download on vectracor.com; the only stable URL is the one Numed Healthcare
# (VectraCor's UK reseller) publishes on its support portal. The URL carries no version and the portal
# exposes no version feed, so the package version is read from the nested MSI and the ZIP ETag is the
# change signal. The server also answers Last-Modified, which the framework keeps as the ReleaseTime
# fallback, so nothing here records it by hand.
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'msi'
  InstallerUrl        = 'https://downloads.numed.co.uk/software/qrs/Cardioview.zip'
}

# The ZIP holds an InstallShield shell (setup.exe, ISSetupPrerequisites, cab payload) next to
# CardioView.msi. setup.exe only adds the Visual C++ 2015+ x86 prerequisite that the manifest declares
# separately, and its "run setup.exe" guard custom action does not fire under msiexec, so the nested MSI
# is the installable payload and NestedInstallerFiles comes from the manifest rather than this task.
$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = {
    param($Path)
    $Extracted = Expand-TempArchive -Path $Path -Name '*.msi' -CollisionAction Error
    try {
      $MsiFiles = @(Get-ChildItem -LiteralPath $Extracted -Recurse -File -Filter '*.msi')
      if ($MsiFiles.Count -ne 1) { throw "Expected exactly one MSI in $Path, found $($MsiFiles.Count)." }
      Import-DumplingsPlugin 'Installer.MSI'
      Read-ProductVersionFromMsi -Path $MsiFiles[0].FullName
    } finally {
      Remove-Item -LiteralPath $Extracted -Recurse -Force -ErrorAction SilentlyContinue
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
