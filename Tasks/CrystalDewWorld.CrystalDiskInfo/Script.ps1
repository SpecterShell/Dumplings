param($Context)

$ProjectName = 'crystaldiskinfo'
$RootPath = ''
$PatternPath = '(\d+(?:\.\d+)+[a-zA-Z]?)'
$PatternFilename = 'CrystalDiskInfo\d+(?:_\d+)+[a-zA-Z]?.*\.exe'

$Object1 = Invoke-RestMethod -Uri "https://sourceforge.net/projects/${ProjectName}/rss?path=${RootPath}"
$Assets = $Object1.Where({ $_.title.'#cdata-section' -match "^$([regex]::Escape($RootPath))/${PatternPath}/${PatternFilename}$" -and $_.title.'#cdata-section' -notmatch 'Aoi|KureiKei|Shizuku' })

# Version
$Context.CurrentState.Version = [regex]::Match($Assets[0].title.'#cdata-section', "^$([regex]::Escape($RootPath))/${PatternPath}/").Groups[1].Value

if ($Assets2 = $Object1.Where({ $_.title.'#cdata-section' -eq "${RootPath}/$($Context.CurrentState.Version)/CrystalDiskInfo$($Context.CurrentState.Version.Replace('.', '_')).exe" })) {
  $Assets = $Assets2
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Assets[0].link | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
$Candidate = $TaskUpdate.CandidateState
if ($TaskUpdate.NeedsMetadata) {
  try {
    # This timestamp belongs to the selected edition's installer, not the shared history.
    $Candidate.ReleaseTime = [datetime]::ParseExact($Assets[0].pubDate, 'ddd, dd MMM yyyy HH:mm:ss "UT"', (Get-Culture -Name 'en-US')) | ConvertTo-UtcDateTime -Id 'UTC'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  # The legacy fallback may use a noncanonical installer; do not defer notes for it.
  if ($Assets2) {
    foreach ($Locale in $Context.Config.Ice.Locales) {
      $null = Register-DumplingsTaskIce -Context $Context -CurrentState $Candidate -Target @{
        PackageIdentifier = $Context.Config.WinGetIdentifier
        PackageVersion    = $Candidate.Version
        SourceVersion     = $Candidate.Version
        PackageLocale     = $Locale
      } -Lookup @{}
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Candidate
