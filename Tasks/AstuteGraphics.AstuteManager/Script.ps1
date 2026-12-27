param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://files.astutegraphics.com/AstuteManager.msi'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'Auto'
  ReadVersion = { param($Path) Import-DumplingsPlugin 'Installer.MSI'; Read-ProductVersionFromMsi -Path $Path }
}

if ($Result.NeedsMetadata) {
  try {
    $Object1 = Invoke-WebRequest -Uri 'https://astutegraphics.com/support/astutemanager-updates' | ConvertFrom-Html

    $ReleaseNotesNode = $Object1.SelectSingleNode("//div[contains(@class, 'card') and contains(.//div[@class='card-header'], 'Version $($Result.CandidateState.Version)')]")
    if ($ReleaseNotesNode) {
      # ReleaseTime
      $Result.CandidateState.ReleaseTime = [datetime]::ParseExact(
        [regex]::Match(
          $ReleaseNotesNode.SelectSingleNode('.//div[@class="card-header"]').InnerText,
          '([A-Za-z]+\W+\d{1,2}(?:st|nd|rd|th)\W+20\d{2})'
        ).Groups[1].Value,
        [string[]]@(
          "MMMM d'st', yyyy",
          "MMMM d'nd', yyyy",
          "MMMM d'rd', yyyy",
          "MMMM d'th', yyyy"
        ),
        (Get-Culture -Name 'en-US'),
        [System.Globalization.DateTimeStyles]::None
      ).ToString('yyyy-MM-dd')

      # ReleaseNotes (en-US)
      $Result.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectNodes('.//div[@class="card-header"]/following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Result.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

Complete-DumplingsTaskUpdate -Context $Context -Update $Result
