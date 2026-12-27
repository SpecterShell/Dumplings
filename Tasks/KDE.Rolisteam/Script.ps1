param($Context)

$Prefix = 'https://cdn.kde.org/ci-builds/rolisteam/rolisteam/'

$Object1 = Invoke-WebRequest -Uri $Prefix

$Prefix += ($Object1.Links.Where({ try { $_.href.StartsWith('release-') } catch {} }).href | Sort-Object -Property { [ChunkVersion]($_) } -Bottom 1) + 'windows/'

$Object2 = Invoke-WebRequest -Uri $Prefix

$InstallerName = $Object2.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('x86_64') } catch {} }, 'First')[0].href
$VersionMatches = [regex]::Match($InstallerName, '(?<LongVersion>(?<ShortVersion>\d+(?:\.\d+)+)-\d+)')

# Version
$Context.CurrentState.Version = $VersionMatches.Groups['LongVersion'].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Prefix $InstallerName
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl | Rename-Item -NewName { "${_}.exe" } -PassThru | Select-Object -ExpandProperty 'FullName'
  Import-DumplingsPlugin 'Installer.NSIS'
  $NSISInfo = Get-NSISInfo -Path $InstallerFile
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $NSISInfo.DisplayVersion.Split('/')[-1].Trim()
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
