param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://lastpass.com/lmiapi/check-win-installer-version' -Method Post -Body (
  @{
    version  = $Context.Status.Contains('New') ? '4.0.0.0' : $Context.LastState.Version
    isManual = $true
  } | ConvertTo-Json -Compress
)

if ($Object1.isUpdateAvailable -eq $false) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.url
}

$Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
# Version
Import-DumplingsPlugin 'Installer.MSI'
$Context.CurrentState.Version = $InstallerFile | Read-ProductVersionFromMsi

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://lastpass.com/upgrade.php' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[@class='relnotes']/table/tr/td[1]/h3[contains(text(), '$($TaskUpdate.CandidateState.Version.Split('.')[0..2] -join '.')')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact(
        [regex]::Match($ReleaseNotesTitleNode.InnerText, '([a-zA-Z]+\s+\d{1,2}[a-zA-Z]+\s+\d{4})').Groups[1].Value,
        # "[string[]]" is needed here to convert "array" object to string array
        [string[]]@(
          "MMMM d'st' yyyy",
          "MMMM d'nd' yyyy",
          "MMMM d'rd' yyyy",
          "MMMM d'th' yyyy"
        ),
        (Get-Culture -Name 'en-US'),
        [System.Globalization.DateTimeStyles]::None
      ).ToString('yyyy-MM-dd')

      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h3'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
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
