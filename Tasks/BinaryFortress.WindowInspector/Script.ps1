param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.binaryfortress.com/UpdateCheck/' -Method Post -Headers @{'BFAPI-TargetProductID' = '126' } -Body (
  @{
    cpu = 64
  } | ConvertTo-Json -Compress
)

# Version
$Context.CurrentState.Version = $Object1.update.version | ConvertFrom-Base64 -Encoding 'utf-16'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri ($Object1.update.urlDownloadInstaller | ConvertFrom-Base64 -Encoding 'utf-16')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.binaryfortress.com/WindowInspector/ChangeLog/' | ConvertFrom-Html

    $ReleaseNotesNode = $Object2.SelectSingleNode("//div[@class='row']/div[contains(.//div[@class='TableTitleText'], 'v$($Context.CurrentState.Version -replace '(\.0+)+$')')]")
    if ($ReleaseNotesNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesNode.SelectSingleNode('.//div[@class="TableTitleText"]').InnerText, '([a-zA-Z]+\W+\d+\W+\d+)').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('.//div[contains(@class, "TableTitleContent")]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
