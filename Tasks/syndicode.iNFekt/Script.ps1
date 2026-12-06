param($Context)

$Object1 = [regex]::Match((Invoke-RestMethod -Uri 'https://infekt.ws/prog/CurrentVersion.txt'), '(?s)\{\{\{(.+)\}\}\}').Groups[1].Value | ConvertFrom-Ini

# Version
$Context.CurrentState.Version = $Object1._.'latest[stable].1'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1._.'autoupdate_download[stable].1/087'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://infekt.ws/' | ConvertFrom-Html

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
      [regex]::Match(
        $Object2.SelectSingleNode('/html/body/div/header/p[2]/text()[2]').InnerText,
        '\((.+)\)'
      ).Groups[1].Value,
      # "[string[]]" is necessary for converting array object into string array
      [string[]]@(
        "MMM d'st' yyyy", "MMMM d'st' yyyy",
        "MMM d'nd' yyyy", "MMMM d'nd' yyyy",
        "MMM d'rd' yyyy", "MMMM d'rd' yyyy",
        "MMM d'th' yyyy", "MMMM d'th' yyyy"
      ),
      (Get-Culture -Name 'en-US'),
      [System.Globalization.DateTimeStyles]::None
    ).ToString('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
