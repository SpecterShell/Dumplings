param($Context)

$Prefix = 'https://gnupg.org'

$Object1 = Invoke-WebRequest -Uri "${Prefix}/download/index.html"

$InstallerName = $Object1.Links.Where({ try { $_.href -match 'gnupg-w32-[\d\.]+_\d+\.exe$' } catch {} }, 'First')[0].href

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerName, 'gnupg-w32-([\d\.]+)_\d+\.exe').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Prefix + $InstallerName
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact([regex]::Match($InstallerName, 'gnupg-w32-[\d\.]+_(\d+)\.exe').Groups[1].Value, 'yyyyMMdd', $null).ToString('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = [System.IO.StreamReader]::new((Invoke-WebRequest -Uri 'https://git.gnupg.org/cgi-bin/gitweb.cgi?p=gnupg.git;a=blob_plain;f=NEWS;hb=HEAD').RawContentStream)

    while (-not $Object2.EndOfStream) {
      $String = $Object2.ReadLine()
      if ($String.Contains("Changes also found in $($Context.CurrentState.Version)")) {
        break
      } elseif ($String.Contains("Noteworthy changes in version $($Context.CurrentState.Version)")) {
        $Object2.ReadLine() | Out-Null
        break
      }
    }
    if (-not $Object2.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $Object2.EndOfStream) {
        $String = $Object2.ReadLine()
        if (-not $String.Contains('Changes also found in') -and $String -notmatch '^\S+') {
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
