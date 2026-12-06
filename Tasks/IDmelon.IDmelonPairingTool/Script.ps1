param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.idmelon.com/downloads/pairing_tool/meta.json'
$Object2 = $Object1.apps.Where({ $_.id -eq 'pairingtool' })[0].platforms.Where({ $_.title -eq 'Windows' })[0].versions.Where({ $_.title -eq 'Stable' })[0]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.link
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'Auto'
  ReadVersion = { param($Path) Read-FileVersionFromExe -Path $Path }
}

if ($Result.NeedsMetadata) {
  try {
    $Object4 = $Object1.apps.Where({ $_.id -eq 'pairingtool' })[0].platforms.Where({ $_.title -eq 'Windows' })[0].changeLog.Where({ $_.version -eq ($Result.CandidateState.Version.Split('.')[0..2] -join '.') })
    if ($Object4) {
      # ReleaseTime
      $Result.CandidateState.ReleaseTime = $Object4[0].date | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $Result.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object4[0].description | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Result.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

Complete-DumplingsTaskUpdate -Context $Context -Update $Result
