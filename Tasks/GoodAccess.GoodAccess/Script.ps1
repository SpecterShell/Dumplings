param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.goodaccess.com/v7/updates/app' -Method Post -Body @{
  channel    = ''
  os_version = '{}'
} -UserAgent "os=windows;app_version=$($Context.Status.Contains('New') ? '4.7.7': $Context.LastState.Version);device_uuid=00000000-0000-0000-0000-000000000000" -SkipHeaderValidation

if (-not $Object1.update_available) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

$Object2 = Invoke-RestMethod -Uri $Object1.data.manifest_url

# Version
$Context.CurrentState.Version = $Object2.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.download_url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.timestamp | ConvertFrom-UnixTimeSeconds
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://support.goodaccess.com/product-changelog/windows' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h2[contains(., '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # Remove anchors
      $Object2.SelectNodes("//div[contains(@class, 'hash') and contains(./a/@aria-label, 'Direct link to heading')]").ForEach({ $_.Remove() })
      # Remove pseudoBefore
      $Object2.SelectNodes("//div[contains(./div/@style, '--pseudoBefore')]").ForEach({ $_.Remove() })

      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -notin @('h1', 'h2'); $Node = $Node.NextSibling) { $Node }
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = 'https://support.goodaccess.com/product-changelog/windows' + '#' + $ReleaseNotesTitleNode.Attributes['id'].Value
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
