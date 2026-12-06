param($Context)

$Page = Invoke-WebRequest -Uri 'https://www.groeneveld-beka.com/software/'
$Link = $Page.Links.Where({ try { $_.href -match 'PC-?GINA' -and $_.href -notmatch 'BreakAlube' -and $_.href.EndsWith('.zip') } catch {} }, 'First')[0].href

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType        = 'zip'
  NestedInstallerType  = 'burn'
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = "$($Link | Split-Path -LeafBase).exe" })
  InstallerUrl         = $Link
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile $Context.CurrentState.Installer[0].NestedInstallerFiles[0].RelativeFilePath | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted $Context.CurrentState.Installer[0].NestedInstallerFiles[0].RelativeFilePath
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile2 | Read-ProductVersionFromExe
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
