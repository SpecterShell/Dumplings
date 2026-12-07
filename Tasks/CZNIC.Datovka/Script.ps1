param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://datovka.nic.cz/Version' | Read-ResponseContent

# Version
$Context.CurrentState.Version = $Object1.Trim().TrimStart('_')

$Object2 = Invoke-RestMethod -Uri 'https://datovka.nic.cz/Packages' | ConvertFrom-StringData -Delimiter ','

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object2.WIN32_INST_EXE
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'wix'
  InstallerUrl  = $Object2.WIN32_INST_MSI
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object2.WIN64_INST_EXE
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $Object2.WIN64_INST_MSI
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object3 = [System.IO.StreamReader]::new((Invoke-WebRequest -Uri 'https://gitlab.nic.cz/datovka/datovka/-/raw/HEAD/ChangeLog').RawContentStream)

    while (-not $Object3.EndOfStream) {
      $String = $Object3.ReadLine()
      if ($String -match "^$([regex]::Escape($TaskUpdate.CandidateState.Version))") {
        if ($String -match '(20\d{2}-\d{1,2}-\d{1,2})') {
          # ReleaseTime
          $TaskUpdate.CandidateState.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'
        } else {
          Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($TaskUpdate.CandidateState.Version)"
        }
        break
      }
    }
    if (-not $Object3.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $Object3.EndOfStream) {
        $String = $Object3.ReadLine()
        if ($String -notmatch '^\d+(\.\d+)+ ') {
          $ReleaseNotesObjects.Add($String)
        } else {
          break
        }
      }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObjects | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (cs-CZ)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'cs-CZ'
      Key    = 'ReleaseNotesUrl'
      Value  = $null
    }

    $Prefix = 'https://www.datovka.cz/cs/'
    $Object4 = Invoke-WebRequest -Uri $Prefix
    if ($ReleaseNotesUrlLink = $Object4.Links.Where({ try { $_.href.Contains('datovka') -and $_.href.Contains($TaskUpdate.CandidateState.Version) } catch {} }, 'First')) {
      # ReleaseNotesUrl (cs-CZ)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'cs-CZ'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl = Join-Uri $Prefix $ReleaseNotesUrlLink[0].href
      }

      $Object5 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html
      # ReleaseNotes (cs-CZ)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'cs-CZ'
        Key    = 'ReleaseNotes'
        Value  = $Object5.SelectNodes('.//div[@role="main"]/p[@class="article-meta"]/following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (cs-CZ) and ReleaseNotesUrl (cs-CZ) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
