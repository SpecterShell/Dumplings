param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$State, [string]$InstallerFile)
  $InstallerFileExtracted = New-TempFolder
  $Object2 = $null
  $Object3 = $null
  try {
    7z.exe e -aoa -ba -bd -y -o"$InstallerFileExtracted" $InstallerFile 'ReleaseNotes.txt' | Out-Host
    $InstallerFile3 = (Get-Item -Path (Join-Path $InstallerFileExtracted 'ReleaseNotes.txt')).FullName
    $Object2 = [System.IO.File]::OpenRead($InstallerFile3)
    $Object3 = [System.IO.StreamReader]::new($Object2)

    while (-not $Object3.EndOfStream) {
      $String = $Object3.ReadLine()
      if ($String -match "Version $([regex]::Escape($State.Version))") {
        if ($String -match '(\d{1,2}-[a-zA-Z]+-20\d{2})') {
          $State.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'
        } else {
          Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($State.Version)"
        }
        $null = $Object3.ReadLine()
        break
      }
    }
    if (-not $Object3.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $Object3.EndOfStream) {
        $String = $Object3.ReadLine()
        if ($String -notmatch 'Version \d+(\.\d+)+') {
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
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($State.Version)"
    }

  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  } finally {
    if ($Object3) { $Object3.Dispose() }
    elseif ($Object2) { $Object2.Dispose() }
    Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
  }
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri 'https://www.folder-size-explorer.com/download-fse.php'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'Header'
  HeaderName  = 'x-goog-hash'
  SelectValue = { param($Values) @($Values) -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_.StartsWith('md5=') } | ForEach-Object { $_.Substring(4) } }
  LegacyState = @{ ValidatorField = 'Hash' }
  ReadVersion = {
    param($Path)
    $Extracted = New-TempFolder
    try {
      7z.exe e -aoa -ba -bd -y -o"$Extracted" $Path 'FolderSizeExplorer.msi' | Out-Host
      Read-ProductVersionFromMsi -Path (Join-Path $Extracted 'FolderSizeExplorer.msi')
    } finally {
      Remove-Item -LiteralPath $Extracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
    }
  }
}
if ($Result.NeedsMetadata -and $Result.Artifacts[0].Path) { Get-ReleaseNotes -State $Result.CandidateState -InstallerFile $Result.Artifacts[0].Path }
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
