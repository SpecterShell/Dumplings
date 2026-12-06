param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.fotosizer.com/VersionInfo.asmx' -Method Post -Headers @{
  SOAPAction = 'http://tempuri.org/IsNewerVersionAvailable'
} -Body @'
<?xml version="1.0" encoding="utf-8"?>
<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema">
  <soap:Body>
    <IsNewerVersionAvailable xmlns="http://tempuri.org/">
      <sInstalledVersion></sInstalledVersion>
    </IsNewerVersionAvailable>
  </soap:Body>
</soap:Envelope>
'@ -ContentType 'text/xml; charset=utf-8'
$Object2 = $Object1.Envelope.Body.IsNewerVersionAvailableResponse.IsNewerVersionAvailableResult | ConvertFrom-Xml

# Version
$Context.CurrentState.Version = $Object2.VersionInfo.NewVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri 'https://downloads.fotosizer.com/' $Object2.VersionInfo.SetupFilename
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.fotosizer.com/Versions' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[contains(./span/text(), 'v$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
        [regex]::Match(
          $ReleaseNotesTitleNode.InnerText,
          '(\d{1,2}(?:st|nd|rd|th)\W+[a-zA-Z]+\W+20\d{2})'
        ).Groups[1].Value,
        [string[]]@(
          "d'st' MMMM yyyy"
          "d'nd' MMMM yyyy"
          "d'rd' MMMM yyyy"
          "d'th' MMMM yyyy"
        ),
        (Get-Culture -Name 'en-US'),
        [System.Globalization.DateTimeStyles]::None
      ).ToString('yyyy-MM-dd')

      # Remove li icon
      $Object2.SelectNodes('//i[contains(@class, "icon-li")]').ForEach({ $_.Remove() })

      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'br'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
