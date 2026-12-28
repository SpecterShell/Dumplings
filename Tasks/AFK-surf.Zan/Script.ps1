param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://zan.bz/r/latest.json'
$Object2 = $Object1.signed | ConvertFrom-Base64 | ConvertFrom-Json

# Version
$Context.CurrentState.Version = $Object2.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = "https://zan.bz/r/$($Object2.platforms.'win32-x64'.installer.url)" | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = [datetime]::Parse($Object2.publishedAt).ToUniversalTime()

    $ReleaseNotesNode = ((Invoke-WebRequest -Uri 'https://zan.bz/changelog').Content | ConvertFrom-Html).SelectSingleNode("//article[@id='v$($Update.CandidateState.Version)']")
    if ($ReleaseNotesNode) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = @($ReleaseNotesNode.SelectSingleNode('.//h2[@class="cl-summary"]'), $ReleaseNotesNode.SelectSingleNode('.//ul[@class="cl-items"]')) | Where-Object { $_ } | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = "https://zan.bz/changelog#v$($Update.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No changelog entry found for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
