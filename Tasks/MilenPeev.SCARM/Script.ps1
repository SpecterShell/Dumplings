param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.scarm.info/scarm2.xml'

# Version
$Context.CurrentState.Version = $Object1.XML_DIZ_INFO.Program_Info.Program_Version.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.XML_DIZ_INFO.Web_Info.Download_URLs.Primary_Download_URL.Trim() -replace '^http://', 'https://'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.scarm.info/index.php?page=version-history' | ConvertFrom-Html
    $RowNode = $Object2.SelectSingleNode("//tr[td[2]/b[normalize-space(.)='$($TaskUpdate.CandidateState.Version)']]")
    if ($RowNode) {
      $DateMatch = [regex]::Match($RowNode.SelectSingleNode('./td[1]').InnerText, '\d{2}\.\d{2}\.\d{4}')
      if ($DateMatch.Success) {
        # ReleaseTime
        $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact($DateMatch.Value, 'dd.MM.yyyy', [cultureinfo]::InvariantCulture).ToString('yyyy-MM-dd')
      }

      $NotesCell = $RowNode.SelectSingleNode('./td[2]')
      $VersionNode = $NotesCell.SelectSingleNode('./b[1]')
      if ($VersionNode) {
        $VersionNode.Remove() | Out-Null
      }

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $NotesCell | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
