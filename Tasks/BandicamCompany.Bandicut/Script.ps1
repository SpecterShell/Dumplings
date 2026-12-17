param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.bandicam.com/bandicut-video-cutter/version_eng.ini' | ConvertFrom-Ini

$Uri1 = Join-Uri 'https://dl.bandicam.com/' $Object1.DEFAULT.DOWNLOAD_EXE_PATH

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Uri1
}

$TrackingOptions = [ordered]@{
  Validator           = 'ETag'
  NotifyOnChanged     = $false
  ReadVersion         = { param($Path, $Installer) ($Path | Read-ProductVersionRawFromExe).ToString() }
  ResolveInstallerUrl = {
    param($Version, $RealVersion, $Installer, $Path)
    $ArchiveUrl = "https://dl.bandicam.com/bandicut/old/bandicut-setup-${Version}.exe"
    try {
      $null = Invoke-WebRequest -Uri $ArchiveUrl -Method Head
      return $ArchiveUrl
    } catch {
      $StatusCode = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 0 }
      if ($StatusCode -in 404, 410) {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "${ArchiveUrl} doesn't exist (HTTP $StatusCode), fallback to ${Uri1}"
        return $null
      }
      throw
    }
  }
}

if ($Context.LastState -and -not $Context.LastState.Contains('InstallerTracking')) {
  $Entry = [ordered]@{ Architecture = 'x64' }
  if ($Context.LastState.Contains('ETag') -and @($Context.LastState['ETag']).Count -gt 0) {
    $Entry['Validator'] = 'ETag'
    $Entry['Values'] = @($Context.LastState['ETag'])
  }
  if ($Context.LastState.Contains('InstallerSha256') -and $Context.LastState['InstallerSha256'] -is [string] -and $Context.LastState['InstallerSha256'] -cmatch '\A[a-fA-F0-9]{64}\z') {
    $Entry['Sha256'] = $Context.LastState['InstallerSha256'].ToUpperInvariant()
  }
  if ($Context.LastState.Contains('Mode') -and $Context.LastState['Mode'] -is [bool]) {
    $Entry['Promoted'] = [bool]$Context.LastState['Mode']
  }
  if ($Entry.Count -gt 1) { $TrackingOptions['LegacyBaseline'] = @($Entry) }
}

$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking $TrackingOptions -AllowRollback
if ($Result.NeedsMetadata) {
  try {
    $Object3 = Invoke-WebRequest -Uri $Object1.DEFAULT.DOWNLOAD_NOTICE_URL | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//h3[contains(., '$($Result.CandidateState.Version.Split('.')[0..2] -join '.')')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Result.CandidateState.ReleaseTime = [datetime]::ParseExact(
        [regex]::Match($ReleaseNotesTitleNode.InnerText, '(\d{1,2}/\d{1,2}/20\d{2})').Groups[1].Value,
        'MM/dd/yyyy',
        $null
      ).ToString('yyyy-MM-dd')

      # ReleaseNotes (en-US)
      $Result.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Result.CandidateState.Version.Split('.')[0..2] -join '.')"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object3 = Invoke-WebRequest -Uri "$($Object1.DEFAULT.DOWNLOAD_NOTICE_URL)&lang=zh" | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//h3[contains(., '$($Result.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Result.CandidateState.ReleaseTime = [regex]::Matches($ReleaseNotesTitleNode.InnerText, '(20\d{2}/\d{1,2}/\d{1,2})')[-1].Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (zh-CN)
      $Result.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Result.CandidateState.Version.Split('.')[0..2] -join '.')"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
