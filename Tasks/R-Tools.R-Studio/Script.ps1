param($Context)

$Page = Invoke-WebRequest -Uri 'https://www.r-studio.com/Data_Recovery_Download.shtml'

# Installer
$InstallerUrl = ($Page.Links | Where-Object { $_.href -and $_.href.EndsWith('.exe') -and $_.href.Contains('/downloads/RStudio9.exe') } | Select-Object -First 1 -ExpandProperty href) | ConvertTo-UnescapedUri
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerUrl
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerUrl
}

$PageText = $Page.Content -replace '(?s)<[^>]+>', ' '
$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'ETag'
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

  try {
    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = 'https://forum.r-tt.com/viewtopic.php?t=4853'
    }

    $Document = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html
    $ReleaseNotesTitleNode = $Document.SelectSingleNode("//strong[starts-with(normalize-space(.),'R-Studio for Windows $($Update.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and !($Node.NodeType -eq 'Element' -and $Node.Name -eq 'strong' -and $Node.InnerText -match '^\s*R-Studio for Windows\s+\d'); $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
