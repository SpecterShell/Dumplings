param($Context)

$InstallerUrl = (Get-RedirectedUrl -Uri 'https://launcher-public-service-prod06.ol.epicgames.com/launcher/api/installer/download/EpicGamesLauncherSetup-x86_64.exe') -replace '\?.*$'

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '/EGLv2/(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = $InstallerUrl
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    $ReleaseNotesDoc = Invoke-RestMethod -Uri 'https://launcher.epicgames.com/release-notes' | ConvertFrom-Html
    $ReleaseNode = $ReleaseNotesDoc.SelectSingleNode("//li[@data-release=`"$($Update.CandidateState.Version)`"]")
    if ($ReleaseNode) {
      $DateAttr = $ReleaseNode.SelectSingleNode('.//time/@dateTime')
      if ($DateAttr) {
        # ReleaseTime
        $Update.CandidateState.ReleaseTime = [datetime]::ParseExact($DateAttr.Value, 'yyyy-MM-dd', [cultureinfo]::InvariantCulture)
      }

      $Lines = [System.Collections.Generic.List[string]]::new()
      foreach ($Item in $ReleaseNode.SelectNodes('.//ul/li')) {
        $Badge = $Item.SelectSingleNode('.//div[contains(@class,"eds_")]/span')
        if ($Badge) {
          $Lines.Add($Badge.InnerText.Trim())
        }
        foreach ($Paragraph in $Item.SelectNodes('.//p')) {
          $Lines.Add("- $([System.Net.WebUtility]::HtmlDecode($Paragraph.InnerText).Trim())")
        }
      }
      if ($Lines.Count -gt 0) {
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = ($Lines -join "`n") | Format-Text
        }
      }

      # ReleaseNotesUrl (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = "https://launcher.epicgames.com/release-notes#$($Update.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No release notes entry found for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
