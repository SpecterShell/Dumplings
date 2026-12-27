param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'msi'
  InstallerUrl        = Get-RedirectedUrl -Uri 'https://www.mindmanager.com/mm-win-enterprise-admin-64'
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  try {
    7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'MindManager *.msi' | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted 'MindManager *.msi' | Get-Item -Force | Select-Object -First 1
    # RealVersion
    Import-DumplingsPlugin 'Installer.MSI'
    $Context.CurrentState.RealVersion = $InstallerFile2 | Read-ProductVersionFromMsi
  } finally {
    Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
  }

  # PackageName (en-US)
  $Context.CurrentState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'PackageName'
    Value  = "MindManager $($Context.CurrentState.Version.Split('.')[0])"
  }
}

$SubmissionOptions = [ordered]@{}
if ($Context.CurrentState.Version.Split('.')[0] -ne $Context.Config.WinGetIdentifier.Split('.')[-1]) {
  $SubmissionOptions['WinGetNewPackageIdentifier'] = $Context.Config.WinGetIdentifier -replace '\d{2}$', $Context.CurrentState.Version.Split('.')[0]
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState -SubmissionOptions $SubmissionOptions
