param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://www.fjsoft.at/myphoneexplorer/version.php').Content

# Version
$Context.CurrentState.Version = $Object1.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://www.fjsoft.at/files/MyPhoneExplorer_Setup_$($Context.CurrentState.Version).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.fjsoft.at/en/Versions/' | ConvertFrom-Html

    $ReleaseNotesNode = $Object2.SelectSingleNode("//li[contains(@class, 'accordion-item') and contains(./a[@class='accordion-title']/h2/table/tr/td[1], '$($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match(
        $ReleaseNotesNode.SelectSingleNode('./a[@class="accordion-title"]/h2/table/tr/td[2]').InnerText,
        '(\d{4}-\d{1,2}-\d{1,2})'
      ).Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('.//div[contains(@class, "accordion-content")]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object3 = Invoke-WebRequest -Uri 'https://www.fjsoft.at/de/Versionen/' | ConvertFrom-Html

    $ReleaseNotesNode = $Object3.SelectSingleNode("//li[contains(@class, 'accordion-item') and contains(./a[@class='accordion-title']/h2/table/tr/td[1], '$($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime ??= [datetime]::ParseExact(
        [regex]::Match(
          $ReleaseNotesNode.SelectSingleNode('./a[@class="accordion-title"]/h2/table/tr/td[2]').InnerText,
          '(\d{1,2}\.\d{1,2}\.\d{4})'
        ).Groups[1].Value,
        'dd.MM.yyyy',
        $null
      ).ToString('yyyy-MM-dd')

      # ReleaseNotes (de-DE)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'de-DE'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('.//div[contains(@class, "accordion-content")]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (de-DE) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
