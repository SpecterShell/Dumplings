param($Context)

# Version
$Context.CurrentState.Version = [regex]::Match($Global:DumplingsStorage.CPUZDownloadPage.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('-rog') } catch {} }, 'First')[0].href, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'x86'
  InstallerLocale = 'en-US'
  InstallerUrl    = "https://download.cpuid.com/cpu-z/cpu-z_$($Context.CurrentState.Version)-rog-en.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'x64'
  InstallerLocale = 'en-US'
  InstallerUrl    = "https://download.cpuid.com/cpu-z/cpu-z_$($Context.CurrentState.Version)-rog-en.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object1 = $Global:DumplingsStorage.CPUZDownloadPage | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object1.SelectSingleNode("//div[@id='version-history']/div[contains(.//div[@class='version'], '$($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact(
        $ReleaseNotesTitleNode.SelectSingleNode('.//div[@class="date"]').InnerText,
        [string[]]@(
          "MMM dd'st', yyyy", "MMMM dd'st', yyyy",
          "MMM dd'nd', yyyy", "MMMM dd'nd', yyyy",
          "MMM dd'rd', yyyy", "MMMM dd'rd', yyyy",
          "MMM dd'th', yyyy", "MMMM dd'th', yyyy"
        ),
        (Get-Culture -Name 'en-US'),
        [System.Globalization.DateTimeStyles]::None
      ).ToString('yyyy-MM-dd')

      # Workarounds to remove download links and their following nodes in release notes
      $ReleaseNotesTitleNode.SelectSingleNode('.//div[@class="release-content"]//div[contains(@class, "links")]').SelectNodes('.|following-sibling::*').ForEach({ $_.Remove() })

      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.SelectSingleNode('.//div[@class="release-content"]').ChildNodes[0]; $Node -and -not $Node.HasClass('links'); $Node = $Node.NextSibling) { $Node }
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
