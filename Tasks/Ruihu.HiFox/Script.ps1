param($Context)

$ArchiveInfoByPath = @{}
$ReadArchiveInfo = {
  param([string]$Path)
  if ($ArchiveInfoByPath.ContainsKey($Path)) {
    return $ArchiveInfoByPath[$Path]
  }
  $ZipFile = $null
  $RelativeFilePath = $null
  try {
    $ZipFile = [System.IO.Compression.ZipFile]::OpenRead($Path)
    $Entry = $ZipFile.Entries.Where({ $_.Name.EndsWith('.exe') }, 'First')[0]
    if (-not $Entry) { throw "No .exe entry found in archive '$Path'." }
    $RelativeFilePath = $Entry.FullName.Replace('/', '\')
  } finally {
    if ($ZipFile) { $ZipFile.Dispose() }
  }
  $Extracted = New-TempFolder
  try {
    7z.exe e -aoa -ba -bd -y -o"$Extracted" $Path $RelativeFilePath | Out-Host
    $Version = Read-ProductVersionFromExe -Path (Join-Path $Extracted (Split-Path -Path $RelativeFilePath -Leaf))
  } finally {
    Remove-Item -LiteralPath $Extracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
  }
  $Info = @{
    Version          = $Version
    RelativeFilePath = $RelativeFilePath
  }
  $ArchiveInfoByPath[$Path] = $Info
  return $Info
}.GetNewClosure()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'nullsoft'
  InstallerUrl        = 'https://file-assets.hifox.com/download/HiFox-windows-x64-latest.zip'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator      = 'Header'
  HeaderName     = 'x-oss-hash-crc64ecma'
  ReadVersion    = { param($Path) (& $ReadArchiveInfo $Path).Version }.GetNewClosure()
  LegacyBaseline = @(
    @{
      Architecture        = 'x64'
      InstallerType       = 'zip'
      NestedInstallerType = 'nullsoft'
      Validator           = 'Header'
      HeaderName          = 'x-oss-hash-crc64ecma'
      Values              = @($Context.LastState['Hash'])
    }
  )
}
if ($Result.NeedsMetadata -and $Result.Artifacts[0].Path) {
  $ArchiveInfo = & $ReadArchiveInfo $Result.Artifacts[0].Path
  $Result.CandidateState.Installer[0]['NestedInstallerFiles'] = @(
    [ordered]@{
      RelativeFilePath = $ArchiveInfo.RelativeFilePath
    }
  )
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
