param($Context)

$ExportIgneusPrefix = Get-DumplingsTaskExport -From '#Igneus' -Key 'IgneusPrefix'
$ExportIgneusDownloadPage = Get-DumplingsTaskExport -From '#Igneus' -Key 'IgneusDownloadPage'

function Get-ReleaseNotes {
  param([Collections.IDictionary]$State, [string]$InstallerFile)
  $InstallerFileExtracted = $null
  $Object3 = $null
  try {
    $InstallerFileExtracted = New-TempFolder
    7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'history.txt' | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted 'history.txt'
    $Object3 = [System.IO.StreamReader]::new($InstallerFile2)

    while (-not $Object3.EndOfStream) {
      $String = $Object3.ReadLine()
      if ($String.StartsWith($State.Version)) {
        break
      }
    }
    if (-not $Object3.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $Object3.EndOfStream) {
        $String = $Object3.ReadLine()
        if ($String -match '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})') {
          # ReleaseTime
          $State.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'
        } elseif ($String -notmatch '^\d+(?:\.\d+)+') {
          $ReleaseNotesObjects.Add($String)
        } else {
          break
        }
      }
      # ReleaseNotes (en-US)
      $State.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObjects | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($State.Version)"
    }

  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  } finally {
    if ($Object3) {
      $Object3.Dispose()
    }
    if ($InstallerFileExtracted) {
      Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
    }
  }
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $ExportIgneusPrefix $ExportIgneusDownloadPage.Links.Where({ $_.href.EndsWith('.exe') -and $_.href -match 'Setup' -and $_.href -match 'SHC' }, 'First')[0].href
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = { param($Path) $Path | Read-FileVersionFromExe }
}
if ($Result.NeedsMetadata -and $Result.Artifacts[0].Path) { Get-ReleaseNotes -State $Result.CandidateState -InstallerFile $Result.Artifacts[0].Path }
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
