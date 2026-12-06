param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://updates.remoteripple.com/current-version' -Method Post -Body (
  @{
    forced  = $true
    product = 'Remote Ripple'
  } | ConvertTo-Json -Compress
) -ContentType 'application/json; charset=utf-8'

# Version
$Context.CurrentState.Version = $Object1.version
$ShortVersion = $Context.CurrentState.Version.Split('.')[0..2] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://remoteripple.com/downloads/RemoteRipple-${ShortVersion}-setup.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://remoteripple.com/change-log/' | ConvertFrom-Html
    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h2[contains(., '${ShortVersion}')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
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
