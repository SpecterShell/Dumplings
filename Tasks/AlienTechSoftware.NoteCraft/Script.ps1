param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/AlienTechSoftware/notecraft/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('msi') -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'p' -and $Node.InnerText -match 'SmartScreen|SHA256SUMS\.txt|gh attestation verify|android-arm64\.apk|ad-hoc signature') { continue }
        $Node
      }
      # ReleaseNotes (en-GB)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-GB'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-GB) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-GB)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-GB'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
