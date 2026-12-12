param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://riot-optimizer.com/download/' | ConvertFrom-Html

# Version
$Versions = foreach ($Anchor in $Object1.SelectNodes('//a')) {
  if ($Anchor.Attributes['href'].Value -match '^/download/thanks/RIOT-(\d+(?:\.\d+)+)-setup\.exe/?$') { $Matches[1] }
}
$Context.CurrentState.Version = $Versions | Select-Object -Unique | Sort-Object -Property { [ChunkVersion]$_ } -Bottom 1

$Object2 = Invoke-WebRequest -Uri "https://riot-optimizer.com/download/thanks/RIOT-$($Context.CurrentState.Version)-setup.exe/" | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = ($Object2.SelectNodes('//a') | ForEach-Object { $_.Attributes['href'].Value }).Where({ $_.StartsWith('https://downloads.riot-optimizer.com/') -and $_.EndsWith('-setup.exe') }, 'First')[0]
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://riot-optimizer.com/changelog/$($Update.CandidateState.Version)/"
    }
    $Object3 = Invoke-WebRequest -Uri "https://riot-optimizer.com/changelog/$($Update.CandidateState.Version)/" | ConvertFrom-Html

    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Object3.SelectSingleNode('//article//time[@datetime]').Attributes['datetime'].Value

    $ReleaseNotesTitleNode = $Object3.SelectSingleNode('//article/h1')
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
