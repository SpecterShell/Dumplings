param($Context)

$Page = Invoke-WebRequest -Uri 'https://www.r-studio.com/Data_Recovery_Download.shtml'

# Installer
$Link = @($Page.Links | Where-Object { $_.href -and $_.href.EndsWith('.exe') -and $_.href.Contains('/downloads/RStudio9.exe') } | ForEach-Object { $_.href } | Select-Object -Unique)
if ($Link.Count -ne 1) { throw "Expected one R-Studio Windows installer link, found $($Link.Count)." }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Link[0] | ConvertTo-UnescapedUri
}

# Track the rolling installer and read its signed version resource.
$PageText = $Page.Content -replace '(?s)<[^>]+>', ' '
$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'ETag'
  LegacyState = @{ ValidatorField = 'ETag' }
  ReadVersion = {
    param($Path)
    $Info = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
    if ($Info.FileDescription -notmatch '^R-Studio ([0-9]+[.][0-9]+[.][0-9]+)$') { throw 'Unexpected R-Studio file description.' }
    $Version = $Matches[1]
    if ($Info.FileVersion.Replace('.', '') -notlike ($Version.Replace('.', '') + '*')) { throw 'Inconsistent R-Studio version resources.' }
    $Version
  }
}
if ($Update.NeedsMetadata) {
  $Version = $Update.CandidateState.Version
  $Update.CandidateState.Installer[0].ProductCode = "R-Studio $($Version)NSIS"
  try {
    # ReleaseTime
    $DateMatch = [regex]::Match($PageText, 'Date Released:\s*([A-Za-z]{3}\s+\d{1,2}\s+20\d{2})')
    if ($DateMatch.Success) {
      $Update.CandidateState.ReleaseTime = [DateTime]::ParseExact($DateMatch.Groups[1].Value, 'MMM d yyyy', [Globalization.CultureInfo]::GetCultureInfo('en-US'), [Globalization.DateTimeStyles]'AssumeUniversal, AdjustToUniversal')
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No release date on the download page.'
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  # The vendor links its own version-history topic from the version label, and that topic carries the
  # per-build change list. Keep the topic URL first so an older version's URL is never retained.
  $ReleaseNotesUrl = 'https://forum.r-tt.com/viewtopic.php?t=4853'
  $Update.CandidateState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'ReleaseNotesUrl'
    Value  = $ReleaseNotesUrl
  }
  try {
    $Document = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html
    $ReleaseNotesTitleNode = $Document.SelectSingleNode("//strong[starts-with(normalize-space(.),'R-Studio for Windows $($Update.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $Nodes = [System.Collections.Generic.List[object]]::new()
      for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node; $Node = $Node.NextSibling) {
        if ($Node.NodeType -eq 'Element' -and $Node.Name -eq 'strong' -and $Node.InnerText -match '^\s*R-Studio for Windows\s+\d') { break }
        $Nodes.Add($Node)
      }
      $Notes = $Nodes | Get-TextContent | Format-Text
      if ($Notes) {
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Notes
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
