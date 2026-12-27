param($Context)

$ExportMYOBApps = Get-DumplingsTaskExport -From '#MYOB' -Key 'MYOBApps'

$Object1 = $ExportMYOBApps.items.Where({ $_.fields.product -eq 'AccountRight Server Edition' }, 'First')[0]

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.fields.version, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.fields.installerLink
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'RELEASES' | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted 'RELEASES'
  # RealVersion
  Import-DumplingsPlugin 'Source.SquirrelReleases'
  $TaskUpdate.CandidateState.RealVersion = Get-Content -Path $InstallerFile2 -Raw | ConvertFrom-SquirrelReleases | Where-Object -FilterScript { -not $_.IsDelta } | Sort-Object -Property { [ChunkVersion]$_.Version } -Bottom 1 | Select-Object -ExpandProperty Version
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
