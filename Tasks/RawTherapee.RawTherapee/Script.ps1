param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.rawtherapee.com/downloads/'

$Link = $Object1.Links.Where({ try { $_.outerHTML -match 'RawTherapee v(\d+(?:\.\d+)+)' } catch {} }, 'First')[0].href

# Version
$Context.CurrentState.Version = $Matches[1]

$Object2 = Invoke-WebRequest -Uri $Link

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Query        = @{ Architecture = 'x64' }
  InstallerUrl = $Object2.Links.Where({ try { $_.outerHTML.Contains('Windows') -and $_.outerHTML.Contains('x86_64') } catch {} }, 'First')[0].href
}
$Context.CurrentState.Installer += [ordered]@{
  Query        = @{ Architecture = 'arm64' }
  InstallerUrl = $Object2.Links.Where({ try { $_.outerHTML.Contains('Windows') -and $_.outerHTML.Contains('ARM64') } catch {} }, 'First')[0].href
}

# TODO: Implement manifest field removal
# if ($Context.CurrentState.Installer[0].InstallerUrl.EndsWith('.exe')) {
#   $Context.CurrentState.Installer[0].InstallerType = 'inno'
#   $Context.CurrentState.Installer[0].NestedInstallerType = $null
#   $Context.CurrentState.Installer[0].NestedInstallerFiles = $null
# } elseif ($Context.CurrentState.Installer[0].InstallerUrl.EndsWith('.zip')) {
#   $Context.CurrentState.Installer[0].InstallerType = 'zip'
#   $Context.CurrentState.Installer[0].NestedInstallerType = 'inno'
#   $Context.CurrentState.Installer[0].NestedInstallerFiles = @(
#     [ordered]@{
#       RelativeFilePath = "$($Context.CurrentState.Installer[0].InstallerUrl | Split-Path -LeafBase).exe"
#     }
#   )
# } else {
#   throw "Unknown installer type: $($Context.CurrentState.Installer[0].InstallerUrl)"
# }

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Link
    }

    if ($Object2.Content -match 'released on\s+([a-zA-Z]+\W+\d{1,2}\W+20\d{2})') {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
    }

    $Object3 = $Object2 | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//h2[@id='new-features']")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and -not ($Node.Name -eq 'h2' -and $Node.InnerText -match 'SHA-256|News Relevant to|Reporting Bugs'); $Node = $Node.NextSibling) { $Node }
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Link + '#' + $ReleaseNotesTitleNode.Attributes['id'].Value
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
