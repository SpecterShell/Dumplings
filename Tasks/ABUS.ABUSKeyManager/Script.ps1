param($Context)

# Installer
$InstallerUrl = 'https://assets.abus.com/dam/140683_originalFile.zip'
$Context.InstallerFiles[$InstallerUrl] = $ArchiveFile = Get-TempFile -Uri $InstallerUrl
$Archive = [System.IO.Compression.ZipFile]::OpenRead($ArchiveFile)
$InnerName = $Archive.Entries.Where({ $_.Name -eq 'ABUS_SKM_Install.exe' }, 'First')[0].FullName
$Archive.Dispose()

$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x86'
  InstallerType        = 'zip'
  NestedInstallerType  = 'burn'
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = $InnerName
    }
  )
  InstallerUrl         = $InstallerUrl
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = {
    param($Path)
    $Extracted = Expand-TempArchive -Path $Path -Name $InnerName
    try {
      Read-ProductVersionFromExe -Path (Join-Path $Extracted $InnerName)
    } finally {
      Remove-Item -LiteralPath $Extracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
