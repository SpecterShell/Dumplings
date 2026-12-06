param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.highrez.co.uk/downloads/xmbc_changelog.htm' | ConvertFrom-Html

# Version
$Context.CurrentState.Version = [regex]::Match(
  $Object1.SelectSingleNode('/html/body/div[2]/div/b').InnerText,
  '([\d\.]+)'
).Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri 'https://www.highrez.co.uk/scripts/download.asp?package=XMouse'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
      [regex]::Match(
        $Object1.SelectSingleNode('/html/body/div[2]/div/text()').InnerText,
        '\((.+)\)'
      ).Groups[1].Value,
      # "[string[]]" is needed here to convert "array" object to string array
      [string[]]@(
        "d'st' MMM yyyy", "d'st' MMMM yyyy",
        "d'nd' MMM yyyy", "d'nd' MMMM yyyy",
        "d'rd' MMM yyyy", "d'rd' MMMM yyyy",
        "d'th' MMM yyyy", "d'th' MMMM yyyy"
      ),
      (Get-Culture -Name 'en-US'),
      [System.Globalization.DateTimeStyles]::None
    ).ToString('yyyy-MM-dd')

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = ($Object1.SelectNodes('/html/body/div[2]/div/following-sibling::*') | Get-TextContent | Format-Text).Replace("`t", ' ')
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
