param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$CandidateState)
  try {
    $Object1 = Invoke-WebRequest -Uri 'https://orb.net/the-forge/changelog' | ConvertFrom-Html

    $ReleaseNotesNode = $Object1.SelectSingleNode("//div[contains(@class, 'changelog-item') and contains(.//div[contains(@class, 'version-col')], '$($CandidateState.Version)')]")
    if ($ReleaseNotesNode) {
      # ReleaseNotes (en-US)
      $CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('.//div[contains(@class, "release-notes")]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://pkgs.orb.net/earlyaccess/windows/Orb-installer.exe'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromExe }
  AllowRollback = $true
}
if ($DirectETagUpdate.NeedsMetadata) { Get-ReleaseNotes -CandidateState $DirectETagUpdate.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
