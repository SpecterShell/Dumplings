param($Context)

$ReadInstallerInfo = {
  param([string]$Path)
  $InstallerFileExtracted = New-TempFolder
  try {
    7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Path 'Altec DataPrint.msi' | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted 'Altec DataPrint.msi'
    Import-DumplingsPlugin 'Installer.MSI'
    [ordered]@{
      Version                = $InstallerFile2 | Read-ProductVersionFromMsi
      ProductCode            = $InstallerFile2 | Read-ProductCodeFromMsi
      AppsAndFeaturesEntries = @(
        [ordered]@{
          UpgradeCode   = $InstallerFile2 | Read-UpgradeCodeFromMsi
          InstallerType = 'msi'
        }
      )
    }
  } finally {
    Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
  }
}

$Object1 = (Invoke-RestMethod -Uri 'https://altec.nl/wp-json/ecs-altec/download?category=139&selected[facet_146]=term_148&selected[facet_182]=term_183').downloads.Where({ $_.url.EndsWith('.exe') }, 'First')[0]

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.url
}

$ExtractedInfoByPath = @{}
$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = {
    param($Path)
    $Info = & $ReadInstallerInfo $Path
    $ExtractedInfoByPath[$Path] = $Info
    return $Info.Version
  }.GetNewClosure()
}
if ($Result.NeedsMetadata -and $Result.Artifacts[0].Path) {
  $ArtifactPath = $Result.Artifacts[0].Path
  $Info = if ($ExtractedInfoByPath.ContainsKey($ArtifactPath)) { $ExtractedInfoByPath[$ArtifactPath] } else { & $ReadInstallerInfo $ArtifactPath }
  # ProductCode
  $Result.CandidateState.Installer[0]['ProductCode'] = $Info.ProductCode
  # AppsAndFeaturesEntries
  $Result.CandidateState.Installer[0]['AppsAndFeaturesEntries'] = $Info.AppsAndFeaturesEntries
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
