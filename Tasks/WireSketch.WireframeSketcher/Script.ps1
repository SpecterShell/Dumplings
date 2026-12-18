param($Context)

$InstallerX64Url = Get-RedirectedUrl -Uri 'https://wireframesketcher.com/downloads/WireframeSketcher-latest-windows.exe'
$InstallerArm64Url = Get-RedirectedUrl -Uri 'https://wireframesketcher.com/downloads/WireframeSketcher-latest-windows.arm64.exe'

$MatchX64 = [regex]::Match($InstallerX64Url, 'WireframeSketcher-(\d+(?:\.\d+)+)\.exe$')
if (-not $MatchX64.Success) {
  throw "Could not parse version from x64 installer URL: $InstallerX64Url"
}
$MatchArm64 = [regex]::Match($InstallerArm64Url, 'WireframeSketcher-(\d+(?:\.\d+)+)\.arm64\.exe$')
if (-not $MatchArm64.Success) {
  throw "Could not parse version from arm64 installer URL: $InstallerArm64Url"
}

$VersionX64 = $MatchX64.Groups[1].Value
$VersionArm64 = $MatchArm64.Groups[1].Value
if ($VersionX64 -cne $VersionArm64) {
  throw "Inconsistent versions: x64 ($VersionX64) != arm64 ($VersionArm64)"
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerX64Url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerArm64Url
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = 'https://wireframesketcher.com/changelog.html'
    }

    $ChangelogDocument = (Invoke-WebRequest -Uri $ReleaseNotesUrl).Content | ConvertFrom-Html
    $ReleaseAnchor = $ChangelogDocument.SelectSingleNode("//a[@id='$($Update.CandidateState.Version)']")
    if ($ReleaseAnchor) {
      $ReleaseHeading = $ReleaseAnchor.ParentNode.SelectSingleNode('following-sibling::h2[1]')
      $ReleaseDateNode = $ReleaseHeading.SelectSingleNode(".//span[@class='entry-date']")
      if ($ReleaseDateNode) {
        # ReleaseTime
        $Update.CandidateState.ReleaseTime = [datetime]::Parse($ReleaseDateNode.InnerText.Trim(), [System.Globalization.CultureInfo]::InvariantCulture)
      }

      $SummaryNode = $ReleaseHeading.SelectSingleNode(".//span[@class='small']")
      $ReleaseNotesNodes = @(
        if ($SummaryNode) { $SummaryNode }
        for ($Node = $ReleaseHeading.NextSibling; $Node -and $Node.Name -ne 'h2' -and -not ($Node.Name -eq 'p' -and $Node.SelectSingleNode('./a[@id]')); $Node = $Node.NextSibling) {
          $Node
        }
      )

      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = "https://wireframesketcher.com/changelog.html#$($Update.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No changelog entry for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
