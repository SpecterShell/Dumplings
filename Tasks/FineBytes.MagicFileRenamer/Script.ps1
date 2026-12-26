param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.finebytes.com/mfr/update.json'
$Version = if ($Object1.latestStable) { [string]$Object1.latestStable } else { [string]$Object1.latest }
if (-not $Version) {
  throw 'Magic File Renamer version not found in update.json'
}

# Version
$Context.CurrentState.Version = $Version.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = "https://www.finebytes.com/mfr/downloads/setup_mfr_$($Context.CurrentState.Version)-win-x64.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Object2 = Invoke-WebRequest -Uri 'https://www.finebytes.com/mfr/download8' | ConvertFrom-Html
    $ReleaseTimeNode = $Object2.SelectSingleNode("//b[contains(text(),'Release Date')]/parent::*")
    if ($ReleaseTimeNode -and $ReleaseTimeNode.InnerText -match '(\d{4}-\d{2}-\d{2})') {
      $TaskUpdate.CandidateState.ReleaseTime = $Matches[1]
    }

    # ReleaseNotes (en-US)
    $Object3 = Invoke-WebRequest -Uri 'https://www.finebytes.com/mfr/help/intro/whats-new.html' | ConvertFrom-Html
    $VersionRow = $Object3.SelectSingleNode("//tr[@id='v$($TaskUpdate.CandidateState.Version -replace '\.', '-')']")
    $ReleaseNotesNodes = for ($Node = $VersionRow; $Node; $Node = $Node.NextSibling) {
      if ($Node.NodeType -ne 'Element' -or $Node.Name -ne 'tr') { continue }
      if ($Node -ne $VersionRow -and $Node.SelectSingleNode('./td[@class="change-version"]')) { break }
      $Node.SelectSingleNode('./td[last()]')
    }
    if ($ReleaseNotesNodes) {
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = ($ReleaseNotesNodes | ForEach-Object { ($_ | Get-TextContent | Format-Text).Trim() } | Where-Object { $_ }) -join "`n"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://www.finebytes.com/mfr/help/intro/whats-new.html#version-history'
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
