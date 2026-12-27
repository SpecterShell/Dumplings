param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$State)
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.flashbackrecorder.com/express7/changelog' | ConvertFrom-Html

    $MajorMinor = $State.Version.Split('.')[0..1] -join '.'
    $ReleaseNotesTitleNode = $Object2.SelectNodes('//p').Where({ $_.InnerText.Trim() -match "^v$([regex]::Escape($MajorMinor))(?:\s|:|$)" }, 'First')[0]
    if ($ReleaseNotesTitleNode) {
      if ($ReleaseNotesTitleNode.InnerText -match '([a-zA-Z]+\W+\d{1,2}(?:st|nd|rd|th)?\W+20\d{2})') {
        # ReleaseTime
        $State.ReleaseTime = [datetime]::ParseExact(
          $Matches[1],
          [string[]]@(
            "MMM d'st' yyyy", "MMMM d'st' yyyy"
            "MMM d'nd' yyyy", "MMMM d'nd' yyyy"
            "MMM d'rd' yyyy", "MMMM d'rd' yyyy"
            "MMM d'th' yyyy", "MMMM d'th' yyyy"
          ),
          (Get-Culture -Name 'en-US'),
          [System.Globalization.DateTimeStyles]::None
        ).ToString('yyyy-MM-dd')
      } elseif ($ReleaseNotesTitleNode.InnerText -match '(\d{1,2}(?:st|nd|rd|th)?\W+[a-zA-Z]+\W+20\d{2})') {
        # ReleaseTime
        $State.ReleaseTime = [datetime]::ParseExact(
          $Matches[1],
          [string[]]@(
            "d'st' MMM yyyy", "d'st' MMMM yyyy"
            "d'nd' MMM yyyy", "d'nd' MMMM yyyy"
            "d'rd' MMM yyyy", "d'rd' MMMM yyyy"
            "d'th' MMM yyyy", "d'th' MMMM yyyy"
          ),
          (Get-Culture -Name 'en-US'),
          [System.Globalization.DateTimeStyles]::None
        ).ToString('yyyy-MM-dd')
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($State.Version)"
      }

      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'p'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $State.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($State.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://files.flashbackrecorder.com/flashbackexpress7_setup.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator   = 'ETag'
  RequestKey  = 'delivery-optimization-probe-v1'
  Probe       = {
    param($Uri)
    $Response = Get-WinGetDeliveryOptimizationResponseHeader -Uri $Uri
    if ($Response.StatusCode -eq 206) {
      $null = $Response.Headers.Remove('Content-Length')
      $Response.StatusCode = 200
    }
    return $Response
  }
  ReadVersion = { param($Path) $Path | Read-ProductVersionFromExe }
}
if ($Result.NeedsMetadata) {
  if ($Result.Artifacts[0].Path) {
    $InstallerFileExtracted = New-TempFolder
    try {
      7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Result.Artifacts[0].Path '$PLUGINSDIR\setup.msi' | Out-Host
      $InstallerFile2 = Join-Path $InstallerFileExtracted 'setup.msi'
      # ProductCode
      Import-DumplingsPlugin 'Installer.MSI'
      $Result.CandidateState.Installer[0]['ProductCode'] = $InstallerFile2 | Read-ProductCodeFromMsi
      # AppsAndFeaturesEntries + ProductCode
      $Result.CandidateState.Installer[0]['AppsAndFeaturesEntries'] = @(
        [ordered]@{
          UpgradeCode   = $InstallerFile2 | Read-UpgradeCodeFromMsi
          InstallerType = 'wix'
        }
      )
    } finally {
      Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
    }
  }
  Get-ReleaseNotes -State $Result.CandidateState
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
