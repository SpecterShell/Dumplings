param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://smath.com/licensing/api/extensions?extensions=SMathStudio_Desktop&params=1111&editionId=ce6fd0a7-d407-473d-811c-1d9995e83fce&type=software&beta=False'

# Version
$Context.CurrentState.Version = $Object1.extensions.items.item.version

# RealVersion
$VersionParts = $Context.CurrentState.Version.Split('.')
$Context.CurrentState.RealVersion = "$($VersionParts[0..([System.Math]::Min($VersionParts.Length - 1, 2))] -join '.')$($VersionParts.Count -ge 4 ? "-$($VersionParts[3..($VersionParts.Count - 1)])" : '')"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.extensions.items.item.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://smath.com/en-US/view/SMathStudioEnterprise/history' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//*[@id='ver_$($Context.CurrentState.Version -replace '[_.]', '_')']")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotesUrl (en-US)
      # Unlike other packages, only the ReleaseNotesUrl in the en-US locale manfiest will be changed as the ReleaseNotes is empty in other locales
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = 'https://smath.com/view/SMathStudioEnterprise/history' + '#' + $ReleaseNotesTitleNode.Attributes['id'].Value
      }

      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($ReleaseNotesTitleNode.SelectSingleNode('.//*[@itemprop="datePublished"]').InnerText, 'M/d/yyyy', $null).ToString('yyyy-MM-dd')

      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and -not $Node.Attributes.Contains('id'); $Node = $Node.NextSibling) { $Node }
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl, ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
