param($Context)

# x64
$Object1 = $Global:DumplingsStorage.DellCatalog | Select-Xml -XPath '/dm:Manifest/dm:SoftwareComponent[./dm:SupportedDevices/dm:Device/@componentID="107174"]' -Namespace @{ dm = $Global:DumplingsStorage.DellCatalog.Manifest.xmlns } | Select-Object -ExpandProperty 'Node' -Last 1
# arm64
# $Object2 = $Global:DumplingsStorage.DellCatalog2 | Select-Xml -XPath '/dm:Manifest/dm:SoftwareComponent[./dm:SupportedDevices/dm:Device/@componentID="113762"]' -Namespace @{ dm = $Global:DumplingsStorage.DellCatalog2.Manifest.xmlns } | Select-Object -ExpandProperty 'Node' -Last 1

# if ($Object1.vendorVersion -ne $Object2.vendorVersion) {
#   Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object1.vendorVersion)"
#   Write-DumplingsTaskLog -Context $Context -Message "arm64 version: $($Object2.vendorVersion)"
#   throw 'Inconsistent versions detected'
# }

# Version
$Context.CurrentState.Version = $Object1.vendorVersion

# Installer
$Context.CurrentState.Installer += $InstallerX64 = [ordered]@{
  Architecture  = 'x64'
  InstallerUrl  = Join-Uri 'https://downloads.dell.com/' $Object1.path
  # Since 5.7.2 the InstallShield bootstrap aborts when the .NET 10 Desktop Runtime is missing,
  # overriding the auto-detected .NET 8 dependency from the bundled InstallShield runtime records
  Dependencies  = [ordered]@{
    PackageDependencies = @(
      [ordered]@{
        PackageIdentifier = 'Microsoft.DotNet.DesktopRuntime.10'
        MinimumVersion    = '10.0.8'
      }
    )
  }
}
# $Context.CurrentState.Installer += $InstallerARM64 = [ordered]@{
#   Architecture = 'arm64'
#   InstallerUrl = Join-Uri 'https://downloads.dell.com/' $Object2.path
# }

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.dateTime | Get-Date -AsUTC

    # # PackageName
    # $TaskUpdate.CandidateState.Locale += [ordered]@{
    #   Key   = 'PackageUrl'
    #   Value = "https://www.dell.com/support/home/drivers/DriversDetails?driverId=$($Object1.releaseID)"
    # }
    # $TaskUpdate.CandidateState.Locale += [ordered]@{
    #   Locale = 'zh-CN'
    #   Key    = 'PackageUrl'
    #   Value  = "https://www.dell.com/support/home/zh-cn/drivers/DriversDetails?driverId=$($Object1.releaseID)"
    # }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$InstallerX64.InstallerUrl] = $InstallerX64File = Get-TempFile -Uri $InstallerX64.InstallerUrl -UserAgent $WinGetUserAgent
  $InstallerX64FileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerX64FileExtracted}" $InstallerX64File | Out-Host
  $Object3 = Join-Path $InstallerX64FileExtracted 'Mup.xml' | Get-Item | Get-Content -Raw | ConvertFrom-Xml
  $InstallerX64File2 = Join-Path $InstallerX64FileExtracted $Object3.MUPDefinition.executable.executablename
  $InstallerX64Info = Get-InstallShieldMsiInfo -Path $InstallerX64File2 -Name 'DellCommandUpdateApp.msi'
  # AppsAndFeaturesEntries + ProductCode
  $InstallerX64['AppsAndFeaturesEntries'] = @(
    [ordered]@{
      ProductCode   = $InstallerX64['ProductCode'] = $InstallerX64Info.ProductCode
      UpgradeCode   = $InstallerX64Info.UpgradeCode
      InstallerType = 'msi'
    }
  )

  try {
    $Object4 = Join-Path $InstallerX64FileExtracted 'package.xml' | Get-Item | Get-Content -Raw -Encoding unicode | ConvertFrom-Xml

    # ReleaseNotes (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object4.SoftwareComponent.RevisionHistory.Display.'#cdata-section' | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  Remove-Item -Path $InstallerX64FileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
