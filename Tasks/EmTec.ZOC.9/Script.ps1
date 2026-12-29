param($Context)

$X86Feed = [ordered]@{}
foreach ($Line in ((Invoke-WebRequest -Uri 'https://www.emtec.com/cgi-local/updchk.php?format=1.1&app=zoc&os=win&platform=x86').Content -split '\r?\n')) {
  if ($Line -match '^([^=]+)=(.*)$') { $X86Feed[$Matches[1].Trim()] = $Matches[2].Trim() }
}
$X64Feed = [ordered]@{}
foreach ($Line in ((Invoke-WebRequest -Uri 'https://www.emtec.com/cgi-local/updchk.php?format=1.1&app=zoc&os=win&platform=x64').Content -split '\r?\n')) {
  if ($Line -match '^([^=]+)=(.*)$') { $X64Feed[$Matches[1].Trim()] = $Matches[2].Trim() }
}

# Version
$Context.CurrentState.Version = $X64Feed['version']

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'exe'
  InstallerUrl  = "https://www.emtec.com/downloads/zoc/$($X86Feed['filename'])"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = "https://www.emtec.com/downloads/zoc/$($X64Feed['filename'])"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    $ChangesText = (Invoke-WebRequest -Uri $X64Feed['changesurl']).Content
    $EscapedVersion = [regex]::Escape($Update.CandidateState.Version)
    if ($ChangesText -match "(?ms)\*\s+VERSION\s+${EscapedVersion}\s+\((\d{4}-\d{2}-\d{2})\)\s*\r?\n-+\s*\r?\n(.*?)(?:\r?\n-{10,}|\z)") {
      # ReleaseTime
      $Update.CandidateState.ReleaseTime = [datetime]::ParseExact($Matches[1], 'yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)

      # ReleaseNotes (en-US)
      $ReleaseNotes = ($Matches[2] -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) -join "`n"
      if ($ReleaseNotes) {
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes | Format-Text
        }
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
