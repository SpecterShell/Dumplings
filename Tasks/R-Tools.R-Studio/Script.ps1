param($Context)

$Session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
$SessionResponse = (Invoke-WebRequest -Uri 'https://secure.r-tt.com/cgi-bin/Update' -Method Post -WebSession $Session -Body @{
  action       = 'establish_session'
  output       = 'text'
  request_uuid = [guid]::NewGuid().ToString('N').Substring(0, 27)
}).Content
if ($SessionResponse -notmatch '(?m)^session=(\S+)') {
  throw 'Failed to establish R-TT update session.'
}

$ProductsResponse = (Invoke-WebRequest -Uri 'https://secure.r-tt.com/cgi-bin/Update' -Method Post -WebSession $Session -Body @{
  session      = $Matches[1].Trim()
  action       = 'list_products'
  output       = 'text'
  request_uuid = [guid]::NewGuid().ToString('N').Substring(0, 27)
}).Content
if ($ProductsResponse -notmatch '(?ms)^\[rbuild:rsd:win32\]\r?\n(.*?)(?:\r?\n\[|\z)') {
  throw 'Missing [rbuild:rsd:win32] entry in R-TT product list.'
}

$Product = [ordered]@{}
foreach ($Line in ($Matches[1] -split '\r?\n')) {
  if ($Line -match '^([^=]+)=(.*)$') { $Product[$Matches[1].Trim()] = $Matches[2].Trim() }
}

# Version
$Context.CurrentState.Version = "$($Product['version']).$($Product['build'])"

# Installer
$InstallerUrl = $Product['url'] | ConvertTo-UnescapedUri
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

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    if ($Product['date'] -match '^\d{8}$') {
      $Update.CandidateState.ReleaseTime = [datetime]::ParseExact($Product['date'], 'yyyyMMdd', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]'AssumeUniversal, AdjustToUniversal')
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No valid release date in R-TT product list.'
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = $Product['history_url']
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
