param($Context)

$ReadInstallerInfo = {
  param([string]$Path)
  $ZipFile = $null
  $InstallerFileExtracted = $null
  try {
    $ZipFile = [System.IO.Compression.ZipFile]::OpenRead($Path)
    $RelativeFilePath = $ZipFile.Entries.Where({ $_.FullName.EndsWith('.msi') }, 'First')[0].FullName.Replace('/', '\')
    $ZipFile.Dispose()
    $ZipFile = $null
    $InstallerFileExtracted = New-TempFolder
    7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Path $RelativeFilePath | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted $RelativeFilePath | Get-Item -Force | Select-Object -First 1
    Import-DumplingsPlugin 'Installer.MSI'
    [ordered]@{
      Version              = $InstallerFile2 | Read-ProductVersionFromMsi
      NestedInstallerFiles = @([ordered]@{ RelativeFilePath = $RelativeFilePath })
    }
  } finally {
    if ($ZipFile) { $ZipFile.Dispose() }
    if ($InstallerFileExtracted) { Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue }
  }
}

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://img.lucensoftware.com/website/content/download/install/latest/LucenTimelinePreExtracted.zip'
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
