param($Context)

$Response = Invoke-RestMethod -Uri 'https://downloads.keyman.com/api/version/windows/2.0'
$Stable = $Response.windows.stable
$Asset = $Stable.files."keyman-$($Stable.version).exe"

# Version
$Context.CurrentState.Version = [string]$Stable.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'exe'
  InstallerUrl  = "https://downloads.keyman.com/windows/stable/$($Stable.version)/$($Asset.file)"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  $Installer = $Update.CandidateState.Installer[0]
  $Context.InstallerFiles[$Installer.InstallerUrl] = $OuterPath = Get-TempFile -Uri $Installer.InstallerUrl
  $ExtractedPath = New-TempFolder
  try {
    & 7z.exe e -aoa -ba -bd -y "-o$ExtractedPath" $OuterPath 'keymandesktop.msi' | Out-Host
    if ($LASTEXITCODE -ne 0) {
      throw "7z failed to extract keymandesktop.msi with exit code $LASTEXITCODE."
    }

    $MsiPath = Join-Path $ExtractedPath 'keymandesktop.msi'
    Import-DumplingsPlugin 'Installer.MSI'
    $MsiInfo = Get-MsiInstallerInfo -Path $MsiPath

    $Update.CandidateState.RealVersion = $MsiInfo.DisplayVersion
    $Installer['ProductCode'] = $MsiInfo.ProductCode
    $Installer['AppsAndFeaturesEntries'] = @(
      [ordered]@{
        UpgradeCode   = $MsiInfo.UpgradeCode
        InstallerType = 'msi'
      }
    )
  } finally {
    Remove-Item -LiteralPath $ExtractedPath -Recurse -Force -ErrorAction SilentlyContinue
  }

  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = [datetime]::ParseExact($Asset.date, 'yyyy-MM-dd', [cultureinfo]::InvariantCulture)
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
