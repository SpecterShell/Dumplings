param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://download.cpuid.com/cpuid.ver') -replace ';(\r\n|\n)', '$1' | ConvertFrom-Ini

# Version
$Context.CurrentState.Version = $Object1.CPUID_VER.hwmonitor

# RealVersion
$VersionParts = $Context.CurrentState.Version.Split('.')
$Context.CurrentState.RealVersion = "$($VersionParts[0]).$($VersionParts[1])$($VersionParts[2])"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://download.cpuid.com/hwmonitor/hwmonitor_$($Context.CurrentState.RealVersion).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.cpuid.com/softwares/hwmonitor.html' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[@id='version-history']/div[contains(.//div[@class='version'], '$($Context.CurrentState.RealVersion)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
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

      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.SelectSingleNode('.//div[@class="release-content"]').ChildNodes[0]; $Node -and -not $Node.HasClass('links'); $Node = $Node.NextSibling) { $Node }
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
