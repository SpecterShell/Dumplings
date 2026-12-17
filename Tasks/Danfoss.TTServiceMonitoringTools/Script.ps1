param($Context)

$ReadInstallerInfo = {
  param([string]$Path)
  $NestedInstallerFiles = @(7z.exe l -ba -slt $Path '*.exe' | Where-Object -FilterScript { $_ -match '^Path = ' } | ForEach-Object -Process { [ordered]@{ RelativeFilePath = [regex]::Match($_, '^Path = (.+)').Groups[1].Value } } | Select-Object -First 1)
  $InstallerFileExtracted = New-TempFolder
  try {
    7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Path $NestedInstallerFiles[0].RelativeFilePath | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted $NestedInstallerFiles[0].RelativeFilePath -Resolve
    [ordered]@{
      Version              = ($InstallerFile2 | Read-ProductVersionRawFromExe).ToString(3)
      NestedInstallerFiles = $NestedInstallerFiles
    }
  } finally {
    Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
  }
}

$Object1 = Invoke-WebRequest -Uri 'https://www.turbocoroem.com/en/categories-page/compressor-software/'

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.zip') -and $_.href.Contains('tt-smt') } catch {} }, 'First')[0].href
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
  # NestedInstallerFiles
  $Result.CandidateState.Installer[0]['NestedInstallerFiles'] = $Info.NestedInstallerFiles
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
