param($Context)

$DownloadPage = (Invoke-WebRequest -Uri 'https://www.emtec.com/download.html').Content
if ($DownloadPage -notmatch 'zoc((\d)(\d{2})(\d))_x64\.exe') {
  throw 'Failed to find ZOC Windows x64 installer link on https://www.emtec.com/download.html'
}
$BuildCode = $Matches[1]

# Version
$Context.CurrentState.Version = "$($Matches[2]).$($Matches[3]).$($Matches[4])"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'exe'
  InstallerUrl  = "https://www.emtec.com/downloads/zoc/zoc${BuildCode}_x86.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = "https://www.emtec.com/downloads/zoc/zoc${BuildCode}_x64.exe"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    $ChangesText = (Invoke-WebRequest -Uri 'https://www.emtec.com/downloads/zoc/zoc_changes.txt').Content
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
