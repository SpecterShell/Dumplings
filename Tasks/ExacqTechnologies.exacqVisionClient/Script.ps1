param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.exacq.com/downloads/evFileInfo.txt' | ConvertFrom-Ini

if ($Object1.'ev-Client-x64'.Version -ne $Object1.'ev-Client-x64-msi'.Version) {
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object1.'ev-Client-x64-msi'.Version
$ShortVersion = $Context.CurrentState.Version.Split('.')[0..2] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'msi'
  InstallerUrl  = $Object1.'ev-Client-x64-msi'.Link | ConvertTo-Https
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.'ev-Client-x64'.Link | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Object1.'ev-Client-x64-msi'.Date, 'M/d/yyyy', $null).Tostring('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object4 = [System.IO.StreamReader]::new((Invoke-WebRequest -Uri 'https://crm.exacq.com/support/releasenotes/release_notes.php?filepath=/var/www/release/evclientRelNotes.txt').RawContentStream)

    while (-not $Object4.EndOfStream) {
      $String = $Object4.ReadLine()
      if ($String -match "v${ShortVersion}") {
        break
      }
    }
    if (-not $Object4.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $Object4.EndOfStream) {
        $String = $Object4.ReadLine()
        if ($String -notmatch '^\d{1,2}/\d{1,2}/\d{4}') {
          $ReleaseNotesObjects.Add($String)
        } else {
          break
        }
      }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObjects | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
