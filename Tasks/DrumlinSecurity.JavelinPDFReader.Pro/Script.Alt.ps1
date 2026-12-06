param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.drumlinsecurity.co.uk/Service.asmx' -Method Post -Body @'
<?xml version="1.0" encoding="utf-8"?>
<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema">
  <soap:Body>
    <GetLatestVersion xmlns="http://drumlinsecurity.co.uk/">
      <sAppID>JW3P</sAppID>
    </GetLatestVersion>
  </soap:Body>
</soap:Envelope>
'@ -ContentType 'text/xml; charset=utf-8'
$Object2 = $Object1.Envelope.Body.GetLatestVersionResponse.GetLatestVersionResult.diffgram.FullVersionDS.FullVersion

# Version
$Context.CurrentState.Version = "$($Object2.Major).$($Object2.Minor).$($Object2.Revision).$($Object2.Extra)"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://www.drumlinsecurity.com/kits/windows/javelin$($Context.CurrentState.Version)prosetup.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    try {
      $Object3 = Invoke-WebRequest -Uri 'https://www.drumlinsecurity.com/releasenotes.php' | ConvertFrom-Html

      $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//h4[contains(text(), 'Javelin') and contains(text(), 'Pro') and (contains(text(), '$($Context.CurrentState.Version)') or contains(text(), '$('{0}.{1}.{2}{3}' -f $Context.CurrentState.Version.Split('.'))'))]")
      if ($ReleaseNotesTitleNode) {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
          [regex]::Matches($ReleaseNotesTitleNode.InnerText, '([a-zA-Z]+\W+\d{1,2}[a-zA-Z]+\W+20\d{2})')[-1].Groups[1].Value,
          [string[]]@(
            "MMMM d'st' yyyy", "MMM d'st' yyyy",
            "MMMM d'nd' yyyy", "MMM d'nd' yyyy",
            "MMMM d'rd' yyyy", "MMM d'rd' yyyy",
            "MMMM d'th' yyyy", "MMM d'th' yyyy"
          ),
          (Get-Culture -Name 'en-US'),
          [System.Globalization.DateTimeStyles]::None
        ).ToString('yyyy-MM-dd')

        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h4'; $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    if ($Context.CurrentState.Version.Split('.')[0] -ne $Context.Config.WinGetIdentifier.Split('.')[2]) {
      Write-DumplingsTaskLog -Context $Context -Level Error -Message 'Major version update. The WinGet package needs to be updated'
    } else {
      Submit-DumplingsTaskManifest -Context $Context
    }
  }
}
