param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://zoom.bimcollab.com/Downloads/configuration.xml' | Read-ResponseContent | ConvertFrom-Xml
$Object2 = $Object1.configuration.productFamily.Where({ $_.name.Where({ $_.lang -eq 'en' }, 'First').'#text' -eq 'BIMcollab essentials' }, 'First')[0].productGroup.Where({ $_.name.Where({ $_.lang -eq 'en' }, 'First').'#text' -eq 'BIMcollab Zoom' }, 'First')[0].product

# Version
$Context.CurrentState.Version = $Object2.registryVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri ($Object2.url -replace '(?!=/)$', '/')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.bimcollab.com/en/in-app-messages/zoom/' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[contains(@class, 'versionitem') and contains(., 'build number $($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
        [regex]::Match($ReleaseNotesTitleNode.InnerText, '(\d{1,2}-\d{1,2}-20\d{2})').Groups[1].Value,
        'dd-MM-yyyy',
        $null
      ).Tostring('yyyy-MM-dd')

      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and -not ($Node.Attributes.Contains('class') -and $Node.Attributes['class'].Value.Contains('versionitem')); $Node = $Node.NextSibling) { $Node }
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
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
