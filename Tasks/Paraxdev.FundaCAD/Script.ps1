param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installers
$Msi = Select-DumplingsAsset -Assets $Release.assets -Label 'windows x64 msi' -Predicate {
  $_.name -eq 'FundaCAD-windows-x64.msi'
}
$Setup = Select-DumplingsAsset -Assets $Release.assets -Label 'windows x64 setup' -Predicate {
  $_.name -eq 'FundaCAD-windows-x64-setup.exe'
}

$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $Msi.browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Setup.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if ($Release.body) {
      $Document = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'pipetables', 'emojis', 'hardlinebreak'
      $Heading = $Document.SelectSingleNode('//h2')
      $Nodes = for ($Node = $Heading; $Node -and !($Node.Name -eq 'h2' -and $Node.InnerText -match '^Downloads?\b'); $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Nodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No release notes.'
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
