param($Context)

$InstallerUrl = Get-RedirectedUrl -Uri 'https://www.binaryfortress.com/Data/Download/?Package=shellsend&Log=100'

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, 'ShellSend-([\d.]+)\.zip').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $InstallerUrl
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $InstallerUrl
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.binaryfortress.com/ShellSend/ChangeLog/' | ConvertFrom-Html

    $ReleaseNotesNode = $Object2.SelectSingleNode("//div[@class='row']/div[contains(.//div[@class='TableTitleText'], 'v$($Update.CandidateState.Version -replace '(\.0+)+$')')]")
    if ($ReleaseNotesNode) {
      # ReleaseTime
      $Update.CandidateState.ReleaseTime = [regex]::Match($ReleaseNotesNode.SelectSingleNode('.//div[@class="TableTitleText"]').InnerText, '([a-zA-Z]+\W+\d+\W+\d+)').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('.//div[contains(@class, "TableTitleContent")]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://www.binaryfortress.com/ShellSend/ChangeLog/'
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
