param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri 'https://www.octoparse.com/download/latest?os=win' | ConvertTo-UnescapedUri
}

# Version
$Context.CurrentState.Version = [regex]::Match((ConvertTo-UnescapedUri -Uri $Context.CurrentState.Installer[0].InstallerUrl), '(\d+(\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = (Invoke-RestMethod -Uri 'https://www.octoparse.com/api/gql/versions').data.versions.Where({ $_.title -eq $Context.CurrentState.Version }, 'First')

    if ($Object2) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Object2.date.ToUniversalTime()

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object2.content | ConvertFrom-Html | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
