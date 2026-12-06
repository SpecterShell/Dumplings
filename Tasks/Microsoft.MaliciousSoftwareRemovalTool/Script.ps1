param($Context)

# x86
$Object1 = (Invoke-WebRequest -Uri 'https://www.microsoft.com/en-us/download/details.aspx?id=16').Content | Get-EmbeddedJson -StartsFrom 'window.__DLCDetails__=' | ConvertFrom-Json
$Object2 = $Object1.dlcDetailsView.downloadFile | Where-Object -FilterScript { $_.name.EndsWith('.exe') } | Sort-Object -Property { [ChunkVersion]([regex]::Match($_.name, 'V(\d+(?:\.\d+)+)').Groups[1].Value) } -Bottom 1
# x64
$Object3 = (Invoke-WebRequest -Uri 'https://www.microsoft.com/en-us/download/details.aspx?id=9905').Content | Get-EmbeddedJson -StartsFrom 'window.__DLCDetails__=' | ConvertFrom-Json
$Object4 = $Object3.dlcDetailsView.downloadFile | Where-Object -FilterScript { $_.name.EndsWith('.exe') } | Sort-Object -Property { [ChunkVersion]([regex]::Match($_.name, 'V(\d+(?:\.\d+)+)').Groups[1].Value) } -Bottom 1

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object2.url
}
$VersionX86 = [regex]::Match($Object2.name, '(\d+(?:\.\d+)+)').Groups[1].Value
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object4.url
}
$VersionX64 = [regex]::Match($Object4.name, '(\d+(?:\.\d+)+)').Groups[1].Value

if ($VersionX86 -ne $VersionX64) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86: $($VersionX86), x64: $($VersionX64)"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object4.datePublished | Get-Date | ConvertTo-UtcDateTime -Id 'UTC'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
