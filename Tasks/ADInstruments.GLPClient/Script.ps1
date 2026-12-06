param($Context)

$Object1 = Use-PlaywrightPage -Stealth -Screenshot {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.adinstruments.com/support/downloads/windows/glp-client'
  Read-PlaywrightPageContent -Page $Page
}
$Object2 = $Object1 | Get-EmbeddedLinks

# Version
$Context.CurrentState.Version = [regex]::Match($Object1, 'GLP Client (\d+(\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri $Object2.Where({ try { $_.href.EndsWith('.msi') } catch {} }, 'First')[0].href
  Dependencies = @(
    [ordered]@{
      PackageIdentifier = 'ADInstruments.LabChart'
      MinimumVersion    = $Context.CurrentState.Version.Split('.')[0..1] -join '.'
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object2.Where({ try { $_.href.EndsWith('.pdf') -and $_.href.Contains('ReleaseNotes') } catch {} }, 'First')[0].href | ConvertTo-Https
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
