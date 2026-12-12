param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://static.devin.ai/cli/current/manifest.json'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'x64'
  InstallerUrl    = $Object1.platforms.'x86_64-pc-windows'.url
  InstallerSha256 = $Object1.platforms.'x86_64-pc-windows'.sha256.ToUpper()
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'arm64'
  InstallerUrl    = $Object1.platforms.'aarch64-pc-windows'.url
  InstallerSha256 = $Object1.platforms.'aarch64-pc-windows'.sha256.ToUpper()
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://cli.devin.ai/docs/changelog/stable' | ConvertFrom-Html
    # Remove "Download" accordion
    foreach ($Node in @($Object2.SelectNodes('//summary[contains(., "Download ")]')).Where({ $_ })) { $Node.Remove() }

    $ReleaseNotesNode = $Object2.SelectSingleNode("//div[contains(@id, '$($TaskUpdate.CandidateState.Version.Replace('.', '-'))')]")
    if ($ReleaseNotesNode) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('./div[last()]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
