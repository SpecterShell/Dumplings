param($Context)

$ExportQuarkDownloadPage = Get-DumplingsTaskExport -From '#Quark' -Key 'QuarkDownloadPage'

$Match = [regex]::Match($ExportQuarkDownloadPage.Content, '(?s)<h5>QuarkXPress CopyDesk 2025\s*</h5>.*?utm_content=qcd2025v(?<Version>[\d.]+).*?file_url=\s*(?<InstallerUrl>https://files\.quark\.com/Protected/qxp/[^"&\s]+_Win\.zip).*?alt="windows"')
if (-not $Match.Success) { throw 'QuarkXPress CopyDesk 2025 Windows installer link was not found.' }

# Version
$Context.CurrentState.Version = $Match.Groups['Version'].Value

# InstallerUrl
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Match.Groups['InstallerUrl'].Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'QuarkXPress CopyDesk 2025.msi' | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted 'QuarkXPress CopyDesk 2025.msi'
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile2 | Read-ProductVersionFromMsi
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
