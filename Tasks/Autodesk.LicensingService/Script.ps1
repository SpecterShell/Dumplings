param($Context)

$Object1 = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.autodesk.com/support/technical/article/caas/tsarticles/ts/f5IhBc15i0kOwzBb8lcEN.html'
  Read-PlaywrightPageContent -Page $Page
}
$Object2 = $Object1 | Get-EmbeddedJson -StartsFrom 'window.__PRELOADED_STATE__ = ' | ConvertFrom-Json
$Object3 = $Object2.caasData.response | Get-EmbeddedLinks

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object3.Where({ try { $_.href.EndsWith('.zip') -and $_.href -match 'win' -and $_.href -match 'Installer' } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object4 = Use-PlaywrightPage -Stealth -Headless {
      param($Page)
      $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.autodesk.com/support/technical/article/caas/tsarticles/ts/6jWlafu6rb46GKeh4N2ssk.html'
      Read-PlaywrightPageContent -Page $Page
    }
    $Object5 = $Object4 | Get-EmbeddedJson -StartsFrom 'window.__PRELOADED_STATE__ = ' | ConvertFrom-Json
    $Object6 = $Object5.caasData.response.caasContent | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object6.SelectSingleNode("//p[contains(text(), '$($Context.CurrentState.Version)') or contains(span, '$($Context.CurrentState.Version)') or contains(strong, '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode; $Node -and $Node.Name -ne 'hr'; $Node = $Node.NextSibling) { $Node }
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
