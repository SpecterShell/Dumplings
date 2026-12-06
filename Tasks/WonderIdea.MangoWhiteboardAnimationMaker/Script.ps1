param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://mangoanimate.com/clientapi/update' -Headers @{
  'Referer'    = 'app:/HandActionPlayer.swf'
  'User-Agent' = 'AdobeAIR/29.0'
} -Body @{
  version = $Context.Status.Contains('New') ? '2.1.800' : $Context.LastState.Version
  os      = 'Windows 10'
  bit     = '64'
} | Select-Object -ExpandProperty 'Content' | ConvertFrom-Json -AsHashtable

if ($Object1.Size -eq 0) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object1.CurrentVersionNumber

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.FileURL | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl = $Object1.DescriptionURL | ConvertTo-Https
    }

    $Object3 = Invoke-RestMethod -Uri $ReleaseNotesUrl | ConvertFrom-Html

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object3.SelectNodes('//ul[@class="productFeatures"]/li/node()') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
