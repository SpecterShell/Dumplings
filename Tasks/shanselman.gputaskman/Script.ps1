param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/shanselman/gputaskman/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
# The archive keeps a version-stamped top-level directory, so the nested path has to be
# derived from the asset name on every release instead of inherited from the previous manifest.
$Asset = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name -match 'windows' -and $_.name.Contains('x64') }, 'First')
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  NestedInstallerFiles = @([ordered]@{
      RelativeFilePath = "$($Asset.name | Split-Path -LeafBase)\gputaskman.exe"
    })
  InstallerUrl         = $Asset.browser_download_url | ConvertTo-UnescapedUri
}
$Asset = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name -match 'windows' -and $_.name.Contains('arm64') }, 'First')
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'arm64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  NestedInstallerFiles = @([ordered]@{
      RelativeFilePath = "$($Asset.name | Split-Path -LeafBase)\gputaskman.exe"
    })
  InstallerUrl         = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    # The generated body opens with the upgrade and portable-download paragraph and closes with the
    # compare link, so the release notes are the change lists between them.
    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.FirstChild; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'p' -and $Node.InnerText -match 'Upgrade:') { continue }
        if ($Node.Name -match '^h[1-6]$' -and $Node.InnerText -match '^\s*Full Changelog') { continue }
        $Node
      }

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
