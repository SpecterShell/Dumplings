param($Context)

$Object1 = Invoke-WebRequest -Uri 'http://thelightnet.com/update/updatereluxdesktop.php/' -Body @{
  id0       = $Context.Status.Contains('New') ? '25010000' : $Context.LastState.Version -replace '\d+', { $String = $_.Value.PadLeft(2, '0'); $String.SubString($String.Length - 2) } -replace '\.'
  idCounter = '1'
  arch      = 'x64'
} | Read-ResponseContent | ConvertFrom-Ini

if ([string]::IsNullOrEmpty($Object1.program.versionString)) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.program.versionString, '(\d+(?:\.\d+)+)').Groups[1].Value
$ShortVersion = $Context.CurrentState.Version -replace '(\.0+)+$'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://reluxnet.relux.com/download/reluxdesktop/$($Context.CurrentState.Version)/ReluxDesktop_$($Context.CurrentState.Version).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    Import-DumplingsPlugin 'Browser.Playwright'
    $Object2 = Use-PlaywrightPage -Stealth -Headless {
      param($Page)
      $null = Open-PlaywrightPage -Page $Page -Uri 'https://relux.com/release-notes-reluxdesktop'
      Read-PlaywrightLocator -Page $Page -Selector '//*[@id="wrap"]'
    }
    $Object3 = [System.IO.StringReader]::new(($Object2 | ConvertFrom-Html | Get-TextContent))

    while ($Object3.Peek() -ne -1) {
      $String = $Object3.ReadLine()
      if ($String -match "^$([regex]::Escape($ShortVersion))") {
        break
      }
    }
    if ($Object3.Peek() -ne -1) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while ($Object3.Peek() -ne -1) {
        $String = $Object3.ReadLine()
        if ($String -match '^(\d{1,2}\.\d{1,2}\.20\d{2})') {
          # ReleaseTime
          $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact($Matches[1], 'dd.MM.yyyy', $null).ToUniversalTime()
        } elseif ($String -notmatch '^\d+(?:\.\d+)+') {
          $ReleaseNotesObjects.Add($String)
        } else {
          break
        }
      }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObjects | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }

    $Object3.Close()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
