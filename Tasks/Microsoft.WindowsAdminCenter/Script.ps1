param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$CandidateState)
  try {
    $Object3 = Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/MicrosoftDocs/windowsserverdocs/HEAD/WindowsServerDocs/manage/windows-admin-center/support/release-history.md' | Convert-MarkdownToHtml

    $ReleaseNotesNode = $Object3.SelectSingleNode("//li[contains(., '$([regex]::Match($CandidateState.Installer[0].InstallerUrl, '(\d+)\.exe$').Groups[1].Value)')]")
    if ($ReleaseNotesNode) {
      # ReleaseNotes (en-US)
      $CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Object1 = Invoke-WebRequest -Uri 'https://www.microsoft.com/en-us/evalcenter/download-windows-admin-center'

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri $Object1.Links.Where({ try { $_.outerHTML.Contains('Download now') } catch {} }, 'First')[0].href
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromExe }
  AllowRollback = $true
}
if ($DirectETagUpdate.NeedsMetadata) { Get-ReleaseNotes -CandidateState $DirectETagUpdate.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
