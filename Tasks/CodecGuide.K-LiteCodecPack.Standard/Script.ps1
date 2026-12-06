param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://data.codecguide.com/klcp_update.ini' | ConvertFrom-Ini

# Version
$RawVersionLength = $Object1.Complete.version.Length
$Context.CurrentState.Version = $Object1.Complete.version.Insert($RawVersionLength - 1, '.').Insert($RawVersionLength - 2, '.')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://files2.codecguide.com/K-Lite_Codec_Pack_$($Object1.Complete.version)_Standard.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Object1.Complete.date, 'yyyyMMdd', $null).ToString('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://codecguide.com/changelogs_standard.htm' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//td[@class='tdcontent']/h4[contains(text(), 'to $($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h4'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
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
