param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.littlegreenbutton.com/downloads/'

# Installer
# Architecture is fixed to x64: the Advanced Installer MSI has an empty
# Template platform field, so parsing it would wrongly report x86.
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerUrl  = $Object1.Links.Where({ try { $_.href.EndsWith('.msi') } catch {} }, 'First')[0].href
  # The install custom action lgb.install.exe targets .NET 10 (net10.0 WindowsDesktop),
  # overriding the auto-detected .NET 8 dependency that leads to Error 1722 in validation
  Dependencies  = [ordered]@{
    PackageDependencies = @(
      [ordered]@{
        PackageIdentifier = 'Microsoft.DotNet.DesktopRuntime.10'
      }
    )
  }
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
