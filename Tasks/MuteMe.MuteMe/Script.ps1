param($Context)

$Prefix = "https://muteme.io/update/win64/$($Context.Status.Contains('New') ? '0.25.7' : $Context.LastState.Version)/"
Import-DumplingsPlugin 'Source.SquirrelReleases'
$Object1 = Invoke-WebRequest -Uri "${Prefix}RELEASES" | Read-ResponseContent | ConvertFrom-SquirrelReleases | Where-Object -FilterScript { -not $_.IsDelta } | Sort-Object -Property { [ChunkVersion]$_.Version } -Bottom 1

# Version
$Context.CurrentState.Version = $Object1.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'exe'
  InstallerUrl  = "https://muteme-releases.s3.us-east-1.amazonaws.com/releases/$($Context.CurrentState.Version)/windows_64/MuteMe-Client-$($Context.CurrentState.Version) Setup.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = "https://muteme-releases.s3.us-east-1.amazonaws.com/releases/$($Context.CurrentState.Version)/windows_64/MuteMe-Client-$($Context.CurrentState.Version).msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = curl -fsSLA $DumplingsInternetExplorerUserAgent 'https://muteme.com/pages/release-notes' | Join-String -Separator "`n" | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h3[contains(., '$($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact(
        [regex]::Match($ReleaseNotesTitleNode.InnerText, '(\d{1,2}-\d{1,2}-20\d{2})').Groups[1].Value,
        'M-d-yyyy',
        $null
      ).ToString('yyyy-MM-dd')

      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h3'; $Node = $Node.NextSibling) { $Node }
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
