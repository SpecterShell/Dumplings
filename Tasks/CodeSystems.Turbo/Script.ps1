param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://turbo.net/download' | ConvertFrom-Html

# EXE
$Object2 = $Object1.SelectSingleNode('//div[contains(@class, "download-product") and contains(., "Turbo Client for Windows") and not(contains(., "MSI")) and not(contains(., "VHD"))]')
$VersionEXE = [regex]::Match($Object2.SelectSingleNode('./following-sibling::div[@class="download-version"]').InnerText, '(\d+(?:\.\d+)+)').Groups[1].Value

# MSI
$Object3 = $Object1.SelectSingleNode('//div[contains(@class, "download-product") and contains(., "Turbo Client for Windows (MSI)")]')
$VersionMSI = [regex]::Match($Object3.SelectSingleNode('./following-sibling::div[@class="download-version"]').InnerText, '(\d+(?:\.\d+)+)').Groups[1].Value

if ($VersionEXE -ne $VersionMSI) {
  Write-DumplingsTaskLog -Context $Context -Message "EXE version: ${VersionEXE}"
  Write-DumplingsTaskLog -Context $Context -Message "MSI version: ${VersionMSI}"
  throw 'Inconsistent versions detected'
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'exe'
  InstallerUrl  = $Object2.SelectSingleNode('./following-sibling::div[contains(@class, "download-link")]//a').Attributes['href'].Value
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'msi'
  InstallerUrl  = $Object3.SelectSingleNode('./following-sibling::div[contains(@class, "download-link")]//a').Attributes['href'].Value
}

# Version
$Context.CurrentState.Version = $VersionEXE

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($Object2.SelectSingleNode('./following-sibling::div[contains(@class, "download-date")]').InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object4 = Invoke-WebRequest -Uri 'https://turbo.net/docs/releases/client/' | ConvertFrom-Html
    $ReleaseNotesObject = $Object4.SelectSingleNode("//div[@class='release-section' and contains(.//h2, '$($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesObject) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject.SelectSingleNode('.//div[@class="vp-doc"]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
