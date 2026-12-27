param($Context)

$Prefix = 'https://www.izarc.org/downloads/'
$Object1 = Invoke-RestMethod -Uri "${Prefix}update.ini" | ConvertFrom-Ini

# Version
$Context.CurrentState.Version = $Object1.IZArc.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.IZArc.SetupFile
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    Import-DumplingsPlugin 'Browser.Playwright'
    $ReleaseNotesNode = Use-PlaywrightPage -Stealth -Headless {
      param($Page)

      $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.izarc.org/news'
      Read-PlaywrightLocator -Page $Page -Selector "xpath=//article[contains(.//h2, '$($TaskUpdate.CandidateState.Version)')]"
    } | ConvertFrom-Html
    if ($ReleaseNotesNode) {
      # Remove unnecessary list prefixes
      $ReleaseNotesNode.SelectNodes('.//span[@class="text-primary"]').ForEach({ $_.Remove() })
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('.//ul') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
