param($Context)

$PackageLine = '2.8'
$NestedAppxPattern = 'tools/AppX/*/Release/*.appx'
$Architectures = @('x64', 'x86', 'arm', 'arm64')

# Version
$NuGetVersions = (Invoke-RestMethod -Uri 'https://api.nuget.org/v3-flatcontainer/microsoft.ui.xaml/index.json').versions |
  Where-Object -FilterScript { $_ -match "^$([regex]::Escape($PackageLine))\.\d+$" }
$NuGetVersion = [string]($NuGetVersions | Sort-Object -Property { [ChunkVersion]$_ } -Bottom 1)
if ([string]::IsNullOrWhiteSpace($NuGetVersion)) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "No stable Microsoft.UI.Xaml ${PackageLine} package found on nuget.org."
  return
}
$Context.CurrentState.Version = $NuGetVersion

$InstallerUrl = "https://globalcdn.nuget.org/packages/microsoft.ui.xaml.${NuGetVersion}.nupkg"

# Installer
# One entry per architecture; each selects a different nested AppX inside the same .nupkg archive.
foreach ($Architecture in $Architectures) {
  $Context.CurrentState.Installer += [ordered]@{
    Architecture         = $Architecture
    InstallerType        = 'zip'
    NestedInstallerType  = 'appx'
    NestedInstallerFiles = @(
      [ordered]@{
        RelativeFilePath = "tools\AppX\$Architecture\Release\Microsoft.UI.Xaml.2.8.appx"
      }
    )
    InstallerUrl         = $InstallerUrl
  }
}

switch -Regex (Get-DumplingsTaskStatus -Context $Context) {
  'New|Changed|Updated' {
    $Context.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl
    $ExtractedPath = Expand-TempArchive -Path $InstallerFile -Name $NestedAppxPattern -CollisionAction Error
    try {
      # RealVersion
      $AppxInfo = for ($Index = 0; $Index -lt $Architectures.Count; $Index++) {
        $Architecture = $Architectures[$Index]
        $AppxDirectory = Join-Path $ExtractedPath "tools\AppX\$Architecture\Release"
        $AppxFile = @(Get-ChildItem -LiteralPath $AppxDirectory -Filter '*.appx' -File -ErrorAction 'SilentlyContinue')[0]
        if (-not $AppxFile) {
          Write-DumplingsTaskLog -Context $Context -Level Error -Message "The nested AppX for $Architecture is missing from $InstallerUrl."
          return
        }

        $Info = Get-MSIXInfo -Path $AppxFile.FullName -InstallerTypeHint 'appx'
        if ($Info.Architecture -ne $Architecture) {
          Write-DumplingsTaskLog -Context $Context -Level Error -Message "The nested AppX at tools\AppX\$Architecture\Release\$($AppxFile.Name) reports architecture $($Info.Architecture)."
          return
        }

        # SignatureSha256 of a nested AppX is the hash of its own AppxSignature.p7x.
        $Context.CurrentState.Installer[$Index].SignatureSha256 = Get-MSIXSignatureHash -Path $AppxFile.FullName

        $Info
      }

      $IdentityNames = @($AppxInfo.IdentityName | Sort-Object -Unique)
      $IdentityVersions = @($AppxInfo.IdentityVersion | Sort-Object -Unique)
      $PackageFamilyNames = @($AppxInfo.PackageFamilyName | Sort-Object -Unique)
      $ExpectedIdentifier = [string]$Context.Config.WinGetIdentifier
      if ($IdentityNames.Count -ne 1 -or $IdentityVersions.Count -ne 1 -or $PackageFamilyNames.Count -ne 1) {
        Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent nested AppX identity: name $($IdentityNames -join ','), version $($IdentityVersions -join ','), family $($PackageFamilyNames -join ',')."
        return
      }
      if ($IdentityNames[0] -ne $ExpectedIdentifier) {
        Write-DumplingsTaskLog -Context $Context -Level Error -Message "The nested AppX identity name $($IdentityNames[0]) does not match $ExpectedIdentifier."
        return
      }

      $Context.CurrentState.RealVersion = [string]$IdentityVersions[0]
    } finally {
      Remove-Item -LiteralPath $ExtractedPath -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
    }

    try {
      # ReleaseTime
      $Registration = Invoke-RestMethod -Uri "https://api.nuget.org/v3/registration5-semver1/microsoft.ui.xaml/${NuGetVersion}.json"
      $Context.CurrentState.ReleaseTime = [System.DateTimeOffset]::Parse($Registration.published, [System.Globalization.CultureInfo]::InvariantCulture)
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    Submit-DumplingsTaskManifest -Context $Context
  }
}
