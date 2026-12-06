param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://dl.eviware.com/version-update/readyapi-updates.xml'
$Object2 = $Object1.updateDescriptor.entry.Where({ $_.targetMediaFileId -eq '1387' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object2.newVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Object1.updateDescriptor.baseUrl $Object2.fileName
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Uri3 = 'https://support.smartbear.com/readyapi/docs/en/what-s-new/version-history.html'
    $Object3 = Invoke-WebRequest -Uri $Uri3 | ConvertFrom-Html

    if ($ReleaseNotesUrlNode = $Object3.SelectSingleNode("//a[contains(text(), 'ReadyAPI $($Context.CurrentState.Version)')]")) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesUrlNode.InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Value | Get-Date -Format 'yyyy-MM-dd'

      # Don't add this ReleaseNotesUrl as the content may change when a new version is released
      $Object4 = Invoke-WebRequest -Uri (Join-Uri $Uri3 $ReleaseNotesUrlNode.Attributes['href'].Value) | ConvertFrom-Html

      $ReleaseNotesNodes = for ($Node = $Object4.SelectSingleNode('//section[contains(@class, "original-topic")]/div[@class="titlepage"]').NextSibling; $Node -and -not $Node.SelectSingleNode('.//div[@class="titlepage" and contains(., "See Also")]'); $Node = $Node.NextSibling) { $Node }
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
