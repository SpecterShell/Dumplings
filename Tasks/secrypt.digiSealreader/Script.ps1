param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$State)
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.secrypt.de/downloads/1hd82znzdnfabwms/secrypt/digiSeal_office/update_info/digiSeal_reader_update_info.html' | ConvertFrom-Html
    $Object3 = $Object2.SelectSingleNode('/html/body').InnerHtml.Trim() | ConvertFrom-Base64 | ConvertFrom-Xml

    $Object4 = [System.IO.StringReader]::new($Object3.'Update-Info'.Component.Usermsg.language.Where({ $_.name -eq 'EN' }, 'First')[0].message.'#text')

    while ($Object4.Peek() -ne -1) {
      $String = $Object4.ReadLine()
      if ($String.StartsWith("v.$($State.Version)")) {
        if ($String -match '(20\d{6})') {
          # ReleaseTime
          $State.ReleaseTime = [datetime]::ParseExact($Matches[1], 'yyyyMMdd', $null).ToString('yyyy-MM-dd')
        } else {
          Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($State.Version)"
        }
        break
      }
    }
    if ($Object4.Peek() -ne -1) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while ($Object4.Peek() -ne -1) {
        $String = $Object4.ReadLine()
        if ($String -match '^_+$') { break }
        $ReleaseNotesObjects.Add($String)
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

    $Object4.Close()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://www.secrypt.de/downloads/setup_digiSeal_reader.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator             = 'LastModified'
  SkipOlderLastModified = $true
  LegacyBaseline        = @(
    @{
      Validator = 'LastModified'
      Values    = @($Context.LastState['LastModified'])
    }
  )
  ReadVersion           = { param($Path) Read-ProductVersionFromExe -Path $Path }
}
if ($Result.NeedsMetadata) { Get-ReleaseNotes -State $Result.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
