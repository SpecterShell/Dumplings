param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Assets = @($Release.assets | Where-Object { $_.name.EndsWith('.exe') -and $_.name.Contains('amd64') })
$Arm64Assets = @($Release.assets | Where-Object { $_.name.EndsWith('.exe') -and $_.name.Contains('arm64') })
if ($X64Assets.Count -ne 1 -or $Arm64Assets.Count -ne 1) {
  throw "Expected one x64 and one arm64 Windows portable executable, found $($X64Assets.Count) x64 and $($Arm64Assets.Count) arm64."
}

$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'portable'
  InstallerUrl  = $X64Assets[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'portable'
  InstallerUrl  = $Arm64Assets[0].browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Release.body)) {
      $Document = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Notes = for ($Node = $Document.FirstChild; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'h2' -and $Node.InnerText.Trim() -eq 'More') { break }
        if ($Node.Name -eq 'h1' -and $Node.InnerText.Trim() -eq $Release.tag_name) { continue }
        $Node
      }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Notes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

Complete-DumplingsTaskUpdate -Context $Context -Update $Update
