param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.ectdviewer.com/download/'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.msi') -and $_.href -match 'ROSETTA_eCTD_Viewer' -and $_.href -match 'Setup' } catch {} }, 'First')[0].href
}
# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = (Invoke-RestMethod -Uri 'https://www.ectdviewer.com/data/windows_versions.json').versions.Where({ $_.version -eq "R$($Context.CurrentState.Version.Split('.')[0..2] -join '.')" }, 'First')

    if ($Object2) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Object2[0].date | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object2[0].updates | ConvertTo-UnorderedList | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
