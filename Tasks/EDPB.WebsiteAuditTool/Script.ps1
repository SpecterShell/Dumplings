param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://code.europa.eu/api/v4/projects/615/releases/permalink/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -creplace '^v'

if ($Context.CurrentState.Version -match 'a\d*$') {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "The version $($Context.CurrentState.Version) is a pre-release version"
  return
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.assets.links.Where({ $_.url.EndsWith('.exe') }, 'First')[0].url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.released_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.description)) {
      $ReleaseNotesObject = $Object1.description | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node -and -not $Node.InnerText.Contains('SHA2-256'); $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Object1._links.self
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
