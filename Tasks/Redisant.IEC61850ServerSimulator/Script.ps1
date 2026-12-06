param($Context)

$Object1 = Invoke-GitHubApi -Uri "https://api.github.com/repos/chenjing1294/iec61850-server-simulator-release/releases/latest"

# Installer
$Asset = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name -match 'windows' }, 'First')[0]
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

# Version
$Context.CurrentState.Version = [regex]::Match($Asset.name, '(\d+(\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  foreach ($Installer in $Context.CurrentState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    $ZipFile = [System.IO.Compression.ZipFile]::OpenRead($InstallerFile)
    $Installer['NestedInstallerFiles'] = @(
      [ordered]@{
        RelativeFilePath = $ZipFile.Entries.Where({ $_.FullName.EndsWith('.exe') }, 'First')[0].FullName.Replace('/', '\')
      }
    )
    $ZipFile.Dispose()
  }

  foreach ($Locale in $Context.Config.Ice.Locales) {
    $null = Register-DumplingsTaskIce -Context $Context -Target @{
      PackageIdentifier = $Context.Config.WinGetIdentifier
      PackageVersion    = $Context.CurrentState.Version
      SourceVersion     = $Context.CurrentState.Version
      PackageLocale     = $Locale
    } -Lookup @{}
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
