param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://wingware.com/update' -Method Post -Body @{
  protocol     = '1'
  prod         = 'wing-personal'
  osname       = 'win32'
  from_version = $Context.Status.Contains('New') ? '10.0.5.0' : $Context.LastState.Version
  page         = 'update'
  noheader     = '1'
}
$Object2 = [regex]::Match($Object1, 'NEWER:(\d+(?:\.\d+)+)')

if (-not $Object2.Success) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object2.Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://wingware.com/pub/wing-personal/$($Context.CurrentState.Version)/wing-personal-$($Context.CurrentState.Version).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl = "https://wingware.com/pub/wing-personal/$($Context.CurrentState.Version)/CHANGELOG.txt"
    }

    $Object3 = [System.IO.StreamReader]::new((Invoke-WebRequest -Uri $ReleaseNotesUrl).RawContentStream)

    while (-not $Object3.EndOfStream) {
      $String = $Object3.ReadLine()
      if ($String -match "Release $([regex]::Escape($Context.CurrentState.Version -replace '(\.0+)+$'))") {
        break
      }
    }
    if (-not $Object3.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $Object3.EndOfStream) {
        $String = $Object3.ReadLine()
        if ($String -match '^-+$|^Priority:') {
          continue
        }
        if ($String -match '^Date:') {
          # ReleaseTime
          $Context.CurrentState.ReleaseTime = [regex]::Match($String, '([a-zA-Z]+\W+\d{1,2}\W+20\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
          continue
        }
        if ($String -match '^(?:Release|Update) ') {
          break
        }
        $ReleaseNotesObjects.Add($String)
      }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObjects | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object3.Close()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
