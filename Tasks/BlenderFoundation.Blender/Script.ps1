param($Context)

$Prefix = 'https://download.blender.org/release/'

$Object1 = Invoke-WebRequest -Uri $Prefix

$Prefix += $Object1.Links | Where-Object -FilterScript { try { $_.href -match 'Blender\d+(?:\.\d+)+/' } catch {} } | Select-Object -ExpandProperty 'href' | Sort-Object -Property { [version][regex]::Match($_, '(\d+(?:\.\d+)+)').Groups[1].Value } -Bottom 1

$Object2 = Invoke-WebRequest -Uri $Prefix

$InstallerNameX64 = $Object2.Links | Where-Object -FilterScript { try { $_.href.EndsWith('.msi') -and $_.href.Contains('x64') } catch {} } | Select-Object -ExpandProperty 'href' | Sort-Object -Property { [version][regex]::Match($_, '(\d+(?:\.\d+)+)').Groups[1].Value } -Bottom 1
$VersionX64 = [regex]::Match($InstallerNameX64, '(\d+(?:\.\d+)+)').Groups[1].Value

$InstallerNameARM64 = $Object2.Links | Where-Object -FilterScript { try { $_.href.EndsWith('.msi') -and $_.href.Contains('arm64') } catch {} } | Select-Object -ExpandProperty 'href' | Sort-Object -Property { [version][regex]::Match($_, '(\d+(?:\.\d+)+)').Groups[1].Value } -Bottom 1
$VersionARM64 = [regex]::Match($InstallerNameARM64, '(\d+(?:\.\d+)+)').Groups[1].Value

if ($VersionX64 -ne $VersionARM64) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64: ${VersionX64}, arm64: ${VersionARM64}"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Prefix $InstallerNameX64
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = Join-Uri $Prefix $InstallerNameARM64
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  # try {
  #   # ReleaseNotesUrl
  #   $Context.CurrentState.Locale += [ordered]@{
  #     Key   = 'ReleaseNotesUrl'
  #     Value = "https://www.blender.org/download/releases/$($Context.CurrentState.Version.Split('.')[0..1] -join '-')/"
  #   }
  # } catch {
  #   Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  # }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
