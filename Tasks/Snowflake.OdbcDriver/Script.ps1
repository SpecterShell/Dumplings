param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.snowflake.com/content/snowflake-site/global/en/developers/downloads/odbc.model.json'
# x86
$Object2 = [Newtonsoft.Json.Linq.JObject]::Parse($Object1.Content).SelectTokens('$..downloadItems[?(@.fileName.text =~ /snowflake32.+\.msi$/)]').Where({ $true }, 'First')[0].ToString() | ConvertFrom-Json
# x64
$Object3 = [Newtonsoft.Json.Linq.JObject]::Parse($Object1.Content).SelectTokens('$..downloadItems[?(@.fileName.text =~ /snowflake64.+\.msi$/)]').Where({ $true }, 'First')[0].ToString() | ConvertFrom-Json

if ($Object2.version -ne $Object3.version) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object2.version)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object3.version)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object3.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object2.fileName.url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object3.fileName.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object3.releaseDate | Get-Date | ConvertTo-UtcDateTime -Id 'UTC'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $ReleaseNotesUrl = "https://docs.snowflake.com/en/release-notes/clients-drivers/odbc-$((Get-Date).Year).html"
    $Object4 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl
    }

    # Remove anchors
    $Object4.SelectNodes('.//a[@class="headerlink"]').ForEach({ $_.Remove() })

    $ReleaseNotesTitleNode = $Object4.SelectSingleNode("//h2[contains(., 'Version $($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
