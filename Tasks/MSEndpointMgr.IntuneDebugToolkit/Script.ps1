param($Context)



$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/MSEndpointMgr/IntuneDebugToolkit/contents/'
$Path = $Object1.Where({ $_.name.EndsWith('.msi') }, 'First')[0].path

$Object2 = Invoke-GitHubApi -Uri "https://api.github.com/repos/MSEndpointMgr/IntuneDebugToolkit/commits?path=${Path}"

# Version
$Context.CurrentState.Version = [regex]::Match($Path, '(\d+(\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://raw.githubusercontent.com/MSEndpointMgr/IntuneDebugToolkit/$($Object2[0].sha)/${Path}"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = 'https://github.com/MSEndpointMgr/IntuneDebugToolkit/blob/HEAD/README.md'
    }

    $Object2 = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/MSEndpointMgr/IntuneDebugToolkit/HEAD/README.md' | Convert-MarkdownToHtml

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("/h3[contains(text(), '$($Context.CurrentState.Version.Split('.')[0..1] -join '.')')]")
    if ($ReleaseNotesTitleNode) {
      if ($ReleaseNotesTitleNode.InnerText -match '(\d{1,2}-\d{1,2}-20\d{2})') {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Matches[1], 'dd-MM-yyyy', $null).ToString('yyyy-MM-dd')
      }

      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h3'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl + '#' + ($ReleaseNotesTitleNode.InnerText -replace '[^a-zA-Z0-9\-\s]+', '' -replace '\s+', '-').ToLower()
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotesUrl for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
