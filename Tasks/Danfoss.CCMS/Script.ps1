param($Context)

$ReadInstallerInfo = {
  param([string]$Path)
  $ZipFile = $null
  $InstallerFileExtracted = $null
  try {
    $ZipFile = [System.IO.Compression.ZipFile]::OpenRead($Path)
    $RelativeFilePath = $ZipFile.Entries.Where({ $_.FullName.EndsWith('.exe') }, 'First')[0].FullName.Replace('/', '\')
    $ZipFile.Dispose()
    $ZipFile = $null
    $InstallerFileExtracted = New-TempFolder
    7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Path $RelativeFilePath | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted $RelativeFilePath
    [ordered]@{
      Version              = ($InstallerFile2 | Read-ProductVersionRawFromExe).ToString(3)
      NestedInstallerFiles = @([ordered]@{ RelativeFilePath = $RelativeFilePath })
    }
  } finally {
    if ($ZipFile) { $ZipFile.Dispose() }
    if ($InstallerFileExtracted) { Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue }
  }
}

$Object1 = Invoke-WebRequest -Uri 'https://www.turbocoroem.com/en/categories-page/compressor-software/'

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.zip') -and $_.href -match 'ccms' -and $_.href -match 'setup' } catch {} }, 'First')[0].href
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
