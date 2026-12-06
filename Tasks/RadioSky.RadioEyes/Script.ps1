param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$CandidateState)
  try {
    $Object3 = Invoke-WebRequest -Uri 'https://radiosky.com/radioeyes/radioeyesnews.txt'

    if ($Object3.Content -match 'Latest Radio Eyes version: (\d+(?:\.\d+)+)' -and ($Matches[1] -replace '\d+', { ([int]$_.Value).ToString() }) -eq $CandidateState.Version) {
      $Object4 = [System.IO.StreamReader]::new($Object3.RawContentStream)

      while (-not $Object4.EndOfStream) {
        $String = $Object4.ReadLine()
        if ($String.StartsWith("Version $($CandidateState.Version)")) {
          break
        }
      }
      if (-not $Object4.EndOfStream) {
        $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
        while (-not $Object4.EndOfStream) {
          $String = $Object4.ReadLine()
          if ($String -match '^_+$') {
            break
          } elseif ($String -notmatch 'Double\W+Click' -and $String -notmatch '^https?://') {
            $ReleaseNotesObjects.Add($String)
          }
        }
        # ReleaseNotes (en-US)
        $CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesObjects | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($CandidateState.Version)"
      }

      # ReleaseTime
      $CandidateState.ReleaseTime = [datetime]::ParseExact(
        [regex]::Match($Object3.Content, 'Radio Eyes News (\d{1,2}/\d{1,2}/20\d{2})').Groups[1].Value,
        'MM/dd/yyyy',
        $null
      ).ToString('yyyy-MM-dd')
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object4.Close()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Prefix = 'https://radiosky.com/radioeyesishere.html'
$Object1 = Invoke-WebRequest -Uri $Prefix

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromExe }
  AllowRollback = $true
}
if ($DirectETagUpdate.NeedsMetadata) { Get-ReleaseNotes -CandidateState $DirectETagUpdate.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
