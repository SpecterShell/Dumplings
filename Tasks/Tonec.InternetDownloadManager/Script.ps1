param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.internetdownloadmanager.com/download.html'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href | ConvertTo-HtmlDecodedText | Split-Uri -LeftPart Path
}

$VersionMatches = [regex]::Match($InstallerUrl, 'idman((\d)(\d+)build(\d+))')

# Version
$Context.CurrentState.Version = $VersionMatches.Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated|Rollbacked' {
    $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl | Rename-Item -NewName { "${_}.exe" } -PassThru | Select-Object -ExpandProperty 'FullName'
    # RealVersion
    # Read the version statically from the installer's own PE version resource
    # The raw version is 4-part (e.g., 6.43.6.1) while the ARP DisplayVersion carries the first 3 parts
    $Context.CurrentState.RealVersion = (Read-FileVersionRawFromExe -Path $InstallerFile).ToString(3)

    try {
      $Object2 = Invoke-WebRequest -Uri 'https://www.internetdownloadmanager.com/news.html' | ConvertFrom-Html

      $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[contains(@class, 'col-center')]/h3[contains(text(), '$($VersionMatches.Groups[2].Value).$($VersionMatches.Groups[3].Value) Build $($VersionMatches.Groups[4].Value)')]")
      if ($ReleaseNotesTitleNode) {
        $ReleaseNotesTimeNode = $ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::p[@class="subtext"][1]')
        # ReleaseTime
        $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesTimeNode.InnerText, '([a-zA-Z]+\W+\d{1,2},\W+\d{4})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTimeNode.NextSibling; $Node -and $Node.Name -ne 'h3'; $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated|Rollbacked' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated|Rollbacked' {
    Submit-DumplingsTaskManifest -Context $Context
  }
}
