param($Context)

$Object1 = curl -fsSLA $DumplingsInternetExplorerUserAgent 'https://logtagrecorders.com/software/logtag-xpress/' | Join-String -Separator "`n" | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = curl -fsSLIA $DumplingsInternetExplorerUserAgent -w '%{url_effective}' $Object1.SelectSingleNode('//a[text()="Download"]').Attributes['href'].Value | Select-Object -Last 1
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, 'LTXpress_(\d+(r\d+)?)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = New-TempFile
  curl -fsSLA $DumplingsInternetExplorerUserAgent -o $InstallerFile $TaskUpdate.CandidateState.Installer[0].InstallerUrl | Out-Host
  # NestedInstallerFiles
  $TaskUpdate.CandidateState.Installer[0]['NestedInstallerFiles'] = @(7z.exe l -ba -slt $InstallerFile '*.exe' | Where-Object -FilterScript { $_ -match '^Path = ' } | ForEach-Object -Process { [ordered]@{ RelativeFilePath = [regex]::Match($_, '^Path = (.+)').Groups[1].Value } } | Select-Object -First 1)
  $InstallerFileExtracted = Expand-TempArchive -Path $InstallerFile -RelativeFilePath $TaskUpdate.CandidateState.Installer[0].NestedInstallerFiles[0].RelativeFilePath -CollisionAction Rename
  try {
    # RealVersion
    Import-DumplingsPlugin 'Installer.AdvancedInstaller'
    $TaskUpdate.CandidateState.RealVersion = (Get-AdvancedInstallerMsiInfo -Path (Join-Path $InstallerFileExtracted $TaskUpdate.CandidateState.Installer[0].NestedInstallerFiles[0].RelativeFilePath)).DisplayVersion
  } finally {
    Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
