param($Context)

$Object1 = $Global:DumplingsStorage.DellPrecedenceCatalog | Select-Xml -XPath '/dm:Precedence/dm:Demoted/dm:SoftwareComponent[./dm:SupportedDevices/dm:Device/@componentID="107174"]' -Namespace @{ dm = $Global:DumplingsStorage.DellPrecedenceCatalog.Precedence.xmlns } | Select-Object -ExpandProperty 'Node' -Last 1

# Version
$Context.CurrentState.Version = $Object1.vendorVersion

# Installer
$Context.CurrentState.Installer += $InstallerX64 = [ordered]@{
  InstallerUrl = 'https://downloads.dell.com/' + $Object1.path
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.dateTime | Get-Date -AsUTC

    # # PackageName
    # $Context.CurrentState.Locale += [ordered]@{
    #   Key   = 'PackageUrl'
    #   Value = "https://www.dell.com/support/home/drivers/DriversDetails?driverId=$($Object1.releaseID)"
    # }
    # $Context.CurrentState.Locale += [ordered]@{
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
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object4.SoftwareComponent.RevisionHistory.Display.'#cdata-section' | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  Remove-Item -Path $InstallerX64FileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
