param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://procore-drive.s3.amazonaws.com/RELEASES'

# Version
$Context.CurrentState.Version = $Object1.releases[0].version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://procore-drive.s3.amazonaws.com/ProcoreDriveSetup.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.releases[0].datePublished.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://support.procore.com/products/procore-drive/release-notes' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//span[contains(@id, '$($TaskUpdate.CandidateState.Version)')]/following-sibling::h4[1]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime ??= [datetime]::ParseExact(
        [regex]::Match($ReleaseNotesTitleNode.InnerText, '(\d{1,2}/\d{1,2}/20\d{2})').Groups[1].Value,
        'MM/dd/yyyy',
        $null
      ).ToString('yyyy-MM-dd')

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object3 = Invoke-WebRequest -Uri 'https://zh-sg.support.procore.com/products/procore-drive/release-notes' | ConvertFrom-Html

    $ReleaseNotesCNTitleNode = $Object3.SelectSingleNode("//span[contains(@id, '$($TaskUpdate.CandidateState.Version)')]/following-sibling::h4[1]")
    if ($ReleaseNotesCNTitleNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime ??= [datetime]::ParseExact(
        [regex]::Match($ReleaseNotesCNTitleNode.InnerText, '(\d{1,2}/\d{1,2}/20\d{2})').Groups[1].Value,
        'MM/dd/yyyy',
        $null
      ).ToString('yyyy-MM-dd')

      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesCNTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
