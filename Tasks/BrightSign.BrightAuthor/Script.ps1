param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://brightsign-builds.s3.us-east-1.amazonaws.com/web/bs-download-versions.json'

# Version
$Context.CurrentState.Version = $Object1.general.bac.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.general.bac.link
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.general.bac.'release-date' | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Object1.general.bac.'release-notes'
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    Import-DumplingsPlugin 'Browser.Playwright'
    $ReleaseNotesHtml = Use-PlaywrightPage -Stealth -Headless {
      param($Page)

      $null = Open-PlaywrightPage -Page $Page -Uri 'https://docs.brightsign.biz/releases/50'
      Read-PlaywrightLocator -Page $Page -Selector 'xpath=//div[@id="STRIPE_TEMPLATE_EDITOR"]' -Optional -TimeoutMilliseconds 10000
    }
    $ReleaseNotesObject = if ($ReleaseNotesHtml) { $ReleaseNotesHtml | ConvertFrom-Html }
    $ReleaseNotesTitleNode = if ($ReleaseNotesObject) { $ReleaseNotesObject.SelectSingleNode("//div[contains(@class, 'slate-h1') and contains(.//h1, '$($TaskUpdate.CandidateState.Version)')]") }
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and -not $Node.HasClass('slate-h1'); $Node = $Node.NextSibling) {
        if (-not $Node.InnerText.Contains('Download:')) {
          $Node
        }
      }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
