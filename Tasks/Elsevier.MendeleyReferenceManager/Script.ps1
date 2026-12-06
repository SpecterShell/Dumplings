param($Context)

$Prefix = 'https://static.mendeley.com/bin/desktop/'

$Object1 = Invoke-RestMethod -Uri "${Prefix}latest.yml" | ConvertFrom-Yaml

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.files[0].url
}

switch -Regex (Get-DumplingsTaskStatus -Context $Context) {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Object1.releaseDate | Get-Date -AsUTC
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    try {
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = 'https://www.mendeley.com/release-notes-reference-manager/'
      }

      $ReleaseNotesUrl = "https://www.mendeley.com/release-notes-reference-manager/v$($Context.CurrentState.Version)"

      $ReleaseNotesObject = Use-PlaywrightPage -Stealth -Headless {
        param($Page)

        $null = Open-PlaywrightPage -Page $Page -Uri $ReleaseNotesUrl

        # Banner does not show up immediately after loaded. Put a global style here so we don't have to wait.
        $null = Invoke-PlaywrightJavaScript -Page $Page -Expression @'
() => {
  const element = document.createElement('style');
  element.innerText = '#onetrust-consent-sdk { display: none }';
  document.querySelector('head').appendChild(element);
}
'@
        Read-PlaywrightLocator -Page $Page -Selector "xpath=//div[contains(@class, 'rightCol')]"
      } | ConvertFrom-Html
      if (-not [string]::IsNullOrWhiteSpace($ReleaseNotesObject.InnerText)) {
        $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectSingleNode(".//h2[contains(text(), 'v$($Context.CurrentState.Version)')]")
        if ($ReleaseNotesTitleNode) {
          $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
          # ReleaseNotes (en-US)
          $Context.CurrentState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
          }

          # ReleaseNotesUrl
          $Context.CurrentState.Locale += [ordered]@{
            Key   = 'ReleaseNotesUrl'
            Value = $ReleaseNotesUrl
          }
        } else {
          Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotesUrl for version $($Context.CurrentState.Version)"
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotesUrl for version $($Context.CurrentState.Version)"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    Submit-DumplingsTaskManifest -Context $Context
  }
}
