param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.teambition.com/site/client-config'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.download_links.pc, 'Teambition-([\d\.]+)-win\.exe').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.download_links.pc
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    if ($Global:DumplingsStorage.Contains('Teambition') -and $Global:DumplingsStorage.Teambition.Contains($Context.CurrentState.Version)) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Global:DumplingsStorage.Teambition[$Context.CurrentState.Version].ReleaseTime | Get-Date -AsUTC
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
