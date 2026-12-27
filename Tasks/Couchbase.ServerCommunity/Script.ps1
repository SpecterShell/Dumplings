param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.couchbase.com/downloads?family=enterprise-analytics'
  Read-PlaywrightPageContent -Page $Page
} | Get-EmbeddedJson -StartsFrom 'window.downloadData = ' | ConvertFrom-Json -AsHashtable
$Object2 = $Object1.'couchbase-server-community'.Values[0]

# Version
$Context.CurrentState.Version = [regex]::Match($Object2.version, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.downloads.Where({ $_.platforms -match 'Windows' }, 'First')[0].download_link
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://docs.couchbase.com/server/current/release-notes/relnotes.html' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//article/div[@class='sect1' and contains(./h2, '$($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = @($ReleaseNotesTitleNode.SelectSingleNode('./div[@class="sectionbody"]'))
      $ReleaseNotesNodes += for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and -not ($Node.HasClass('sect1') -and $Node.SelectSingleNode('./h2[contains(., "Release")]')); $Node = $Node.NextSibling) { $Node }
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
