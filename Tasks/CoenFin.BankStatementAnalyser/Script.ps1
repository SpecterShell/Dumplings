param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$CandidateState)
  try {
    $Object3 = Invoke-RestMethod -Uri 'https://coenfin.nl/wp-admin/admin-ajax.php?action=get_wdtable&table_id=5' -Method Post -Body @{
      draw               = '1'
      'columns[0][data]' = '0'
      'columns[0][name]' = 'wdt_ID'
      'columns[1][data]' = '1'
      'columns[1][name]' = 'wdt_created_by'
      'columns[2][data]' = '2'
      'columns[2][name]' = 'wdt_created_at'
      'columns[3][data]' = '3'
      'columns[3][name]' = 'wdt_last_edited_by'
      'columns[4][data]' = '4'
      'columns[4][name]' = 'wdt_last_edited_at'
      'columns[5][data]' = '5'
      'columns[5][name]' = 'versie'
      'columns[6][data]' = '6'
      'columns[6][name]' = 'datum'
      'columns[7][data]' = '7'
      'columns[7][name]' = 'opmerkingen'
      'order[0][column]' = '6'
      'order[0][dir]'    = 'desc'
      start              = '0'
      length             = '5'
      wdtNonce           = ($Object1 | ConvertFrom-Html).SelectSingleNode("//input[@name='wdtNonceFrontendServerSide_5']").Attributes['value'].Value
    }

    $ReleaseNotesObject = $Object3.data.Where({ $_[5] -replace '(?<=\.)0+(?=\d)' -eq $CandidateState.Version }, 'First')
    if ($ReleaseNotesObject) {
      # ReleaseTime
      $CandidateState.ReleaseTime = $ReleaseNotesObject[0][6] | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject[0][7] | ConvertFrom-Html | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Object1 = Invoke-WebRequest -Uri 'https://coenfin.nl/bankstatement-converter-and-analyser/'

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and -not $_.href.Contains('Server') } catch {} }, 'First')[0].href
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromExe }
  AllowRollback = $true
}
if ($DirectETagUpdate.NeedsMetadata) { Get-ReleaseNotes -CandidateState $DirectETagUpdate.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate
