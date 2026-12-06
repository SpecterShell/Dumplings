param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://desktop-llm.skywork.ai/skycowork_llm/v1/version'

# Version
$Context.CurrentState.Version = $Object1.data.latest_version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.download_url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://static-us-img.skywork.ai/skycode/changelog/index.html' | ConvertFrom-Html

    $ReleaseNotesNode = $Object2.SelectSingleNode("//article[contains(./div[@class='release-meta'], '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesNode.SelectSingleNode('.//div[@class="release-date"]').InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # Remove "Latest" label
      $ReleaseNotesNode.SelectNodes('.//*[contains(@class, "badge-latest")]').ForEach({ $_.Remove() })
      # Wrap labels
      $ReleaseNotesNode.SelectNodes('.//span[contains(@class, "tag")]').ForEach({ $_.InnerHtml = "[$($_.InnerHtml)] " })
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('.//div[@class="card"]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
