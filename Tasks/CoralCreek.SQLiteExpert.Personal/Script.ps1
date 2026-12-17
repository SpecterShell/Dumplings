param($Context)

$Prefix = 'https://www.sqliteexpert.com/download.html'
$Object1 = Invoke-WebRequest -Uri $Prefix

# x86
$Context.CurrentState.Installer += $InstallerX86 = [ordered]@{
  Architecture = 'x86'
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('Pers') -and $_.href.Contains('32') } catch {} }, 'First')[0].href
}

# x64
$Context.CurrentState.Installer += $InstallerX64 = [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('Pers') -and $_.href.Contains('64') } catch {} }, 'First')[0].href
}

$TrackingOptions = [ordered]@{
  Validator                  = 'LastModified'
  SkipOlderLastModified      = $true
  SkipOlderLastModifiedScope = 'AnyUrl'
  ReadVersion                = { param($Path, $Installer) $Path | Read-FileVersionFromExe }
}

if ($Context.LastState -and -not $Context.LastState.Contains('InstallerTracking')) {
  $LegacyBaseline = @()
  if ($Context.LastState.Contains('LastModified') -and -not [string]::IsNullOrWhiteSpace([string]$Context.LastState['LastModified'])) {
    $LegacyBaseline += [ordered]@{
      Architecture = 'x86'
      Validator    = 'LastModified'
      Values       = @($Context.LastState['LastModified'])
    }
  }
  $X64Entry = [ordered]@{ Architecture = 'x64' }
  if ($Context.LastState.Contains('LastModifiedX64') -and -not [string]::IsNullOrWhiteSpace([string]$Context.LastState['LastModifiedX64'])) {
    $X64Entry['Validator'] = 'LastModified'
    $X64Entry['Values'] = @($Context.LastState['LastModifiedX64'])
  }
  $LastX64 = @($Context.LastState['Installer'] | Where-Object { $_.Architecture -ceq 'x64' })
  if ([string]$Context.LastState['Version'] -ceq '6.2.20.754' -and $LastX64.Count -eq 1 -and [string]$LastX64[0].InstallerUrl -ceq 'https://www.sqliteexpert.com/v6/SQLiteExpertPersSetup64.exe') {
    $X64Entry['Sha256'] = '601F24F4F71AAF58284B818E1BB84767C14E30139911576045EBE320FA29D5F4'
  }
  if ($X64Entry.Count -gt 1) { $LegacyBaseline += $X64Entry }
  if ($LegacyBaseline.Count -gt 0) { $TrackingOptions['LegacyBaseline'] = $LegacyBaseline }
}

$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking $TrackingOptions -AllowRollback
if ($Result.NeedsMetadata) {
  try {
    $Object4 = Invoke-RestMethod -Uri 'https://www.sqliteexpert.com/v5/sqliteexpert.version.js'

    if ($Object4.Contains($Result.CandidateState.Version.Split('.')[0..2] -join '.')) {
      # ReleaseTime
      $Result.CandidateState.ReleaseTime = [regex]::Match($Object4, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Result.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object5 = Invoke-WebRequest -Uri 'https://www.sqliteexpert.com/history.html' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object5.SelectSingleNode("//h3[contains(text(), '$($Result.CandidateState.Version.Split('.')[0..1] -join '.')')]")
    if ($ReleaseNotesTitleNode) {
      # Remove unnecessary elements
      $Object5.SelectNodes('//i[@class="ion-android-checkbox"]').ForEach({ $_.Remove() })
      # ReleaseNotes (en-US)
      $Result.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Result.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
