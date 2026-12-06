param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://dewesoft.com/download/other-software'

$MatchX64 = [regex]::Match($Object1.Content, 'DSCalibrator_(\d+)_x64_release_(\d+)_(\d+)\.exe')
if (-not $MatchX64.Success) { throw 'No DSCalibrator x64 installer found on the download page' }
$MatchX86 = [regex]::Match($Object1.Content, 'DSCalibrator_(\d+)_x86_release_(\d+)_(\d+)\.exe')
if (-not $MatchX86.Success) { throw 'No DSCalibrator x86 installer found on the download page' }

# Version
$Context.CurrentState.Version = "$($MatchX64.Groups[2].Value).$($MatchX64.Groups[3].Value)"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://downloads.dewesoft.com/other-software/$($MatchX64.Value)"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://downloads.dewesoft.com/other-software/$($MatchX86.Value)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    if ($Object1.Content -match '(\d{1,2}/\d{1,2}/\d{4})</td><td[^>]*><div[^>]*><a href="[^"]*DSCalibrator_') {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Matches[1], 'M/d/yyyy', [System.Globalization.CultureInfo]::InvariantCulture).ToString('yyyy-MM-dd')
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
