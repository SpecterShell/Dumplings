param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://download.todesktop.com/241012ess7yxs0e/td-latest.json'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.artifacts.nsis.x64.url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.createdAt.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # Not every Todesktop build gets a matching v<version> tag upstream, so treat it as optional.
    $Object2 = $null
    try {
      $Object2 = Invoke-GitHubApi -Uri "https://api.github.com/repos/Comfy-Org/Comfy-Desktop/releases/tags/v$($Context.CurrentState.Version)"
    } catch {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No GitHub release for version $($Context.CurrentState.Version)"
    }

    if ($Object2) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Object2.published_at.ToUniversalTime()
    }

    if ($Object2 -and -not [string]::IsNullOrWhiteSpace($Object2.body)) {
      $ReleaseNotesObject = $Object2.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node -and -not ($Node.Name -eq 'h2' -and $Node.InnerText -match 'Download Latest|Install'); $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object2 ? $Object2.html_url : 'https://github.com/Comfy-Org/Comfy-Desktop/releases'
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
