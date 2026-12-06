param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://cdn.desktop.baimiaoapp.com/updater/update.json'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.name, 'v(.+)').Groups[1].Value

# Installer
if ($Object1.platforms.'windows-x86_64'.url.Contains('.msi')) {
  $Context.CurrentState.Installer += [ordered]@{
    InstallerType        = 'zip'
    NestedInstallerType  = 'wix'
    InstallerUrl         = $Object1.platforms.'windows-x86_64'.url
    NestedInstallerFiles = @(
      [ordered]@{
        RelativeFilePath = "白描桌面版_$($Context.CurrentState.Version)_x64_zh-CN.msi"
      }
    )
  }
} elseif ($Object1.platforms.'windows-x86_64'.url.Contains('.nsis')) {
  $Context.CurrentState.Installer += [ordered]@{
    InstallerType        = 'zip'
    NestedInstallerType  = 'nullsoft'
    InstallerUrl         = Join-Uri $Object1.platforms.'windows-x86_64'.url 'baimiao_windows.zip'
    NestedInstallerFiles = @(
      [ordered]@{
        RelativeFilePath = "白描桌面版_$($Context.CurrentState.Version)_x64_setup.exe"
      }
    )
  }
} else {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Unknown installer type for version $($Context.CurrentState.Version)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.pub_date.ToUniversalTime()

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.notes | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  foreach ($Installer in $Context.CurrentState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    $ZipFile = [System.IO.Compression.ZipFile]::OpenRead($InstallerFile)
    $Installer['NestedInstallerFiles'] = @(
      [ordered]@{
        RelativeFilePath = $ZipFile.Entries.Where({ $_.Name -match '\.(zip|exe)$' }, 'First')[0].FullName.Replace('/', '\')
      }
    )
    $ZipFile.Dispose()
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
