param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://enterprisedt.com/products/completeftp/doc/guide/html/history.html' | ConvertFrom-Html
$ReleaseNotesNode = $Object1.SelectSingleNode('//tr[position() > 1 and contains(./td[1], "Version")]')

# Version
$Context.CurrentState.Version = [regex]::Match($ReleaseNotesNode.InnerText, 'Version (\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://enterprisedt.com/scripts/getInstaller.php?type=trial'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesNode.InnerText, '(\d{1,2}\W+[a-zA-Z]+\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesNode.SelectSingleNode('./td[2]') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
