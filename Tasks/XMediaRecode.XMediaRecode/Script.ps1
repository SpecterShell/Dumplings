param($Context)

# $Object1 = Invoke-RestMethod -Uri 'https://www.xmedia-recode.de/getCurrentVersion.php' | ConvertFrom-Ini

# # Version
# $Context.CurrentState.Version = $Object1.Update.Version

# # Installer
# $Context.CurrentState.Installer += [ordered]@{
#   InstallerUrl = "https://www.xmedia-recode.de/download/XMediaRecode$($Object1.Update.VersionID)_x64_setup.exe"
# }

$Object1 = Invoke-WebRequest -Uri 'https://www.xmedia-recode.de/en/download.php' | ConvertFrom-Html
# x86
# $Object2 = $Object1.SelectSingleNode('//div[@class="container"]/div[(contains(.//h2/text(), "32 bit") or contains(.//h2/text(), "32bit")) and contains(.//h2/text(), "Installer")][1]//table[@class="download_table"]/tbody')
# x64
$Object3 = $Object1.SelectSingleNode('//div[@class="container"]/div[(contains(.//h2/text(), "64 bit") or contains(.//h2/text(), "64bit")) and contains(.//h2/text(), "Installer")][1]//table[@class="download_table"]/tbody')

# $VersionX86 = $Object2.SelectSingleNode('./tr[1]/td[2]/text()').InnerText.Trim()
$VersionX64 = $Object3.SelectSingleNode('./tr[1]/td[2]/text()').InnerText.Trim()

# if ($VersionX86 -ne $VersionX64) {
#   Write-DumplingsTaskLog -Context $Context -Message "x86 version: ${VersionX86}"
#   Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${VersionX64}"
#   throw 'Inconsistent versions detected'
# }

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'x86'
#   InstallerUrl = $Object2.SelectSingleNode('.//a[@class="download_link"]').Attributes['href'].Value
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object3.SelectSingleNode('.//a[@class="download_link"]').Attributes['href'].Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object4 = Invoke-WebRequest -Uri 'https://www.xmedia-recode.de/en/version.php' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object4.SelectSingleNode("//h2[contains(., '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseTimeNode = $ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::p[1]')
      try {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
          [regex]::Match($ReleaseTimeNode.InnerText, '(\d{1,2}\.\d{1,2}\.\d{4})').Groups[1].Value,
          'dd.MM.yyyy',
          $null
        ).ToString('yyyy-MM-dd')

        $ReleaseNotesNodes = for ($Node = $ReleaseTimeNode.NextSibling; $Node -and -not ($Node.Name -eq 'a' -and $Node.InnerText.Contains('Download')); $Node = $Node.NextSibling) { $Node }
      } catch {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"

        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and -not ($Node.Name -eq 'a' -and $Node.InnerText.Contains('Download')); $Node = $Node.NextSibling) { $Node }
      }

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
