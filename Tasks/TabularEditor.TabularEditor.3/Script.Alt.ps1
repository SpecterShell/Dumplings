param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.tabulareditor.com/UpgradeCheck'

# Version
$Context.CurrentState.Version = $Object1.latest

# RealVersion
$Context.CurrentState.RealVersion = $Object1.shortName

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://cdn.tabulareditor.com/files/TabularEditor.$($Context.CurrentState.Version).x86.Net8.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://cdn.tabulareditor.com/files/TabularEditor.$($Context.CurrentState.Version).x64.Net8.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    try {
      # ReleaseNotesUrl (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = 'https://docs.tabulareditor.com/te3/other/release-notes'
      }

      # ReleaseNotesUrl (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl = "https://docs.tabulareditor.com/te3/other/release-notes/$($Context.CurrentState.RealVersion.Replace('.', '_')).html"
      }

      $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

      $ReleaseNotesTitleNode = $Object2.SelectSingleNode('//*[@id="conceptual-content"]/h2[1]')
      if ($ReleaseNotesTitleNode) {
        # ReleaseNotes (en-US)
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode; $Node -and $Node.Name -ne 'hr'; $Node = $Node.NextSibling) { $Node }
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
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
    if ($Context.CurrentState.Version.Split('.')[0] -ne $Context.Config.WinGetIdentifier.Split('.')[-1]) {
      Write-DumplingsTaskLog -Context $Context -Level Error -Message 'Major version update. The WinGet package needs to be updated'
    } else {
      Submit-DumplingsTaskManifest -Context $Context
    }
  }
}
