param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.finebytes.com/mfr/download8' | ConvertFrom-Html
$InstallerPath = ($Object1.SelectSingleNode("//a[contains(@href,'/mfr/downloads/setup_mfr_') and contains(@href,'-win-x64.exe')]")).GetAttributeValue('href', '')

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerPath, 'setup_mfr_(\d+(?:\.\d+){1,3})-win').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = "https://www.finebytes.com$InstallerPath"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $ReleaseTimeText = ($Object1.SelectSingleNode("//b[contains(text(),'Release Date')]/parent::*")).InnerText
    $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseTimeText, '(\d{4}-\d{2}-\d{2})').Groups[1].Value

    # ReleaseNotes (en-US)
    $Object2 = Invoke-WebRequest -Uri 'https://www.finebytes.com/mfr/help/intro/whats-new.html' | ConvertFrom-Html
    $VersionRow = $Object2.SelectSingleNode("//tr[@id='v$($Context.CurrentState.Version -replace '\.', '-')']")
    $ReleaseNotesNodes = for ($Node = $VersionRow; $Node; $Node = $Node.NextSibling) {
      if ($Node.NodeType -ne 'Element' -or $Node.Name -ne 'tr') { continue }
      if ($Node -ne $VersionRow -and $Node.SelectSingleNode('./td[@class="change-version"]')) { break }
      $Node.SelectSingleNode('./td[last()]')
    }
    if ($ReleaseNotesNodes) {
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = ($ReleaseNotesNodes | ForEach-Object { ($_ | Get-TextContent | Format-Text).Trim() } | Where-Object { $_ }) -join "`n"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://www.finebytes.com/mfr/help/intro/whats-new.html#version-history'
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
