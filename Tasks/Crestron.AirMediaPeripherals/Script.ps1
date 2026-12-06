param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.crestron.com/Products/Featured-Solutions/AirMedia/Airmedia-Apps' | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//tr[contains(./td[1], "AirMedia Peripheral Installer")]')

# Version
$Context.CurrentState.Version = [regex]::Match($Object2.SelectSingleNode('./td[2]').InnerText, '(\d+(?:\.\d+)+)').Groups[1].Value

$Prefix = $Object2.SelectSingleNode('./td[1]//a').Attributes['href'].Value
$Object3 = Invoke-WebRequest -Uri $Prefix

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object3.Links.Where({ try { $_.href.EndsWith('.msi') } catch {} }, 'First')[0].href
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [regex]::Match($Object2.SelectSingleNode('./td[3]').InnerText, '(20\d{2}-\d{1,2}-\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = Join-Uri $Prefix $Object3.Links.Where({ try { $_.outerHTML.Contains('Release Notes') } catch {} }, 'First')[0].href
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
