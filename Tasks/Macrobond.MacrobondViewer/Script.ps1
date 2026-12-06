param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://app1.macrobondfinancial.com/app/UpdateChecker'
$Object2 = $Object1.Update.Product.Where({ $_.Name -eq 'MacrobondViewer.x64' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object2.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture      = 'x64'
  InstallerUrl      = $Object2.PackageUrl
  InstallerSwitches = [ordered]@{
    InstallLocation = "INSTALLDIR=`"<INSTALLPATH>`""
    Custom          = "PATCH=`"$($Object2.Patch.PatchUrl)`" MBSOURCEURL=`"$($Object2.PackageUrl | Split-Uri -Parent)`""
  }
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
