param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.literatureandlatte.com/scappleforwindows/AutoUpdate/updates-x64.xml'

# Version
$Context.CurrentState.Version = $Object1.installerInformation.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = ($Object1.installerInformation.downloadLocationList.downloadLocation.url + $Object1.installerInformation.platformFileList.platformFile.windowsfilename) | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.literatureandlatte.com/scapple/release-notes?os=Windows' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h3[contains(@class, 'accordion-title') and contains(., '$($TaskUpdate.CandidateState.Version.Split('.')[0..2] -join '.')')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact(
        [regex]::Match($ReleaseNotesTitleNode.SelectSingleNode('./div[@class="accordion-date"]').InnerText, '(\d{1,2}[a-zA-Z]+\W+[a-zA-Z]+\W+20\d{2})').Groups[1].Value,
        [string[]]@(
          "d'st' MMMM yyyy",
          "d'nd' MMMM yyyy",
          "d'rd' MMMM yyyy",
          "d'th' MMMM yyyy",
          "d'st' MMMM, yyyy",
          "d'nd' MMMM, yyyy",
          "d'rd' MMMM, yyyy",
          "d'th' MMMM, yyyy"
        ),
        (Get-Culture -Name 'en-US'),
        [System.Globalization.DateTimeStyles]::None
      ).ToString('yyyy-MM-dd')

      # Remove download button
      $Object2.SelectNodes('//a[contains(., "Download")]').ForEach({ $_.Remove() })
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::div[@class="accordion-content"]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
