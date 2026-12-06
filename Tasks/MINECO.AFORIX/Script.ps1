param($Context)

$Prefix = 'https://oficinavirtual.comercio.gob.es/AFORIXUpdater/'
$Object1 = Invoke-WebRequest -Uri $Prefix

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Content, 'Versión\s+([\d.]+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'inno'
  InstallerUrl  = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    if ($Object1.Content -match 'Versión\s+[\d.]+\s+\((\d{1,2}\s+de\s+\S+\s+de\s+\d{4})\)') {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [datetime]::Parse($Matches[1], [System.Globalization.CultureInfo]::GetCultureInfo('es-ES')).ToString('yyyy-MM-dd')
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
