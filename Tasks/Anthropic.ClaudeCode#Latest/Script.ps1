param($Context)

$Prefix = 'https://downloads.claude.ai/claude-code-releases/'

# Version
$Version = (Invoke-WebRequest -Uri "${Prefix}latest").Content.Trim()
$Context.CurrentState.Version = $Version

$Manifest = Invoke-RestMethod -Uri "${Prefix}$Version/manifest.json"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'x64'
  InstallerUrl    = "${Prefix}$Version/win32-x64/claude.exe"
  InstallerSha256 = $Manifest.platforms.'win32-x64'.checksum.ToUpper()
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'arm64'
  InstallerUrl    = "${Prefix}$Version/win32-arm64/claude.exe"
  InstallerSha256 = $Manifest.platforms.'win32-arm64'.checksum.ToUpper()
}

$Update = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($Update.NeedsMetadata) {
  $Candidate = $Update.CandidateState
  try {
    # ReleaseTime
    $Candidate.ReleaseTime = $Manifest.buildDate.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Locale = $Context.Config.Ice.Locale
  Register-DumplingsTaskIce -Context $Context -CurrentState $Candidate -Target @{
    PackageIdentifier = $Context.Config.WinGetIdentifier
    PackageVersion    = $Version
    SourceVersion     = $Version
    PackageLocale     = $Locale
  } -Lookup @{}

  # The initial URL is authored even when notes arrive late. Ice only adds the missing notes.
  $ReleaseNotesUrl = 'https://github.com/anthropics/claude-code/blob/HEAD/CHANGELOG.md'
  if ($Candidate.Locale | Where-Object { $_.Locale -ceq $Locale -and $_.Key -ceq 'ReleaseNotes' }) {
    $ReleaseNotesUrl += '#' + ($Version -replace '[^a-zA-Z0-9\-\s]+', '' -replace '\s+', '-').ToLowerInvariant()
  } else {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes ($Locale) for version $Version"
  }
  $Candidate.Locale += [ordered]@{
    Locale = $Locale
    Key    = 'ReleaseNotesUrl'
    Value  = $ReleaseNotesUrl
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
