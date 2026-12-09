param($Context)

$Object1 = Invoke-GitHubApi -Uri "https://api.github.com/repos/elastic/beats/releases/latest"

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = "https://artifacts.elastic.co/downloads/beats/winlogbeat/winlogbeat-$($Context.CurrentState.Version)-windows-x86_64.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  InstallerUrl         = "https://artifacts.elastic.co/downloads/beats/winlogbeat/winlogbeat-$($Context.CurrentState.Version)-windows-x86_64.zip"
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath     = "winlogbeat-$($Context.CurrentState.Version)-windows-x86_64\winlogbeat.exe"
      PortableCommandAlias = 'winlogbeat'
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = 'https://www.elastic.co/docs/release-notes/beats'
    }

    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html
    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[contains(./h2, '$($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # Keep only the sections of this product plus the shared "All" and "Libbeat" sections
      $Product = $Context.Config.WinGetIdentifier.Split('.')[1]
      $GroupNames = @('All', 'Libbeat', 'Auditbeat', 'Filebeat', 'Heartbeat', 'Metricbeat', 'Osquerybeat', 'Packetbeat', 'Winlogbeat')
      $Include = $true
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and -not $Node.SelectSingleNode('./h2'); $Node = $Node.NextSibling) {
        $StrongNode = $Node.SelectSingleNode('./strong[1]')
        if ($Node.Name -eq 'p' -and $StrongNode -and $Node.InnerText.Trim() -ceq $StrongNode.InnerText.Trim()) {
          $Label = $StrongNode.InnerText.Trim()
          if (@($Label -split ', ' | Where-Object { $_ -cin $GroupNames }).Count -eq @($Label -split ', ').Count) {
            $Include = $Label -eq 'All' -or $Label -eq 'Libbeat' -or $Label -match "\b$Product\b"
          }
        }
        if ($Include) { $Node }
      }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl + '#' + $ReleaseNotesTitleNode.Attributes['id'].Value
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotesUrl for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
