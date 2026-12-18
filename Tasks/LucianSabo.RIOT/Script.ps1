param($Context)

$Response1 = Invoke-WebRequest -Uri 'https://riot-optimizer.com/download/'
$Object1 = $Response1 | ConvertFrom-Html

# Version
$Versions = $Response1.Links | ForEach-Object { if ($_.href -match '^/download/thanks/RIOT-(\d+(?:\.\d+)+)-setup\.exe/?$') { $Matches[1] } }
$Context.CurrentState.Version = $Versions | Select-Object -Unique | Sort-Object -Property { [ChunkVersion]$_ } -Bottom 1

$Response2 = Invoke-WebRequest -Uri "https://riot-optimizer.com/download/thanks/RIOT-$($Context.CurrentState.Version)-setup.exe/"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = ($Response2.Links | ForEach-Object href).Where({ $_.StartsWith('https://downloads.riot-optimizer.com/') -and $_.EndsWith('-setup.exe') }, 'First')[0]
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://riot-optimizer.com/changelog/'
    }

    $Version = $Update.CandidateState.Version
    $Link = $Object1.SelectSingleNode("//a[@href='/changelog/$Version/' or (starts-with(@href, '/changelog/') and substring-after(@href, '#')='$Version')]").Attributes['href'].Value
    if (-not $Link) { throw "No changelog link for $Version" }
    $Uri = [uri]::new([uri]'https://riot-optimizer.com/', $Link)
    $Object3 = Invoke-WebRequest -Uri $Uri | ConvertFrom-Html

    if ($Uri.Fragment) {
      $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//article//h2[@id='$Version']")
      if (-not $ReleaseNotesTitleNode) { throw "Missing changelog section for $Version" }
      $Date = $ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::*[1][self::p]')
      $Notes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) {
        if ($Node -ne $Date) { $Node }
      }
      # ReleaseTime
      $Update.CandidateState.ReleaseTime = [datetime]::ParseExact($Date.InnerText.Trim(), 'd MMMM yyyy', [cultureinfo]::InvariantCulture)
    } else {
      $ReleaseNotesTitleNode = $Object3.SelectSingleNode('//article/h1')
      $Notes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node; $Node = $Node.NextSibling) { $Node }
      # ReleaseTime
      $Update.CandidateState.ReleaseTime = $Object3.SelectSingleNode('//article//time[@datetime]').Attributes['datetime'].Value
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Uri.AbsoluteUri
    }
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Notes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
