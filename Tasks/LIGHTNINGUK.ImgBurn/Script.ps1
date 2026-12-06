param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://download.imgburn.com/_imgburn_version.txt' | Split-LineEndings

# Version
$Context.CurrentState.Version = $Object1[0].Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://download.imgburn.com/SetupImgBurn_$($Context.CurrentState.Version).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.imgburn.com/index.php?act=changelog' | ConvertFrom-Html

    $ReleaseNotesNode = $Object2.SelectSingleNode("//a[@name='$($Context.CurrentState.Version)']/following-sibling::table[1]")
    if ($ReleaseNotesNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
        [regex]::Match($ReleaseNotesNode.SelectSingleNode('./tr[1]').InnerText, '(\d{1,2}[a-zA-Z]+\W+[a-zA-Z]+\W+20\d{2})').Groups[1].Value,
        [string[]]@(
          "d'st' MMMM yyyy",
          "d'nd' MMMM yyyy",
          "d'rd' MMMM yyyy",
          "d'th' MMMM yyyy"
        ),
        (Get-Culture -Name 'en-US'),
        [System.Globalization.DateTimeStyles]::None
      ).ToString('yyyy-MM-dd')

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('./tr[2]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
