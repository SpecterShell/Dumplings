param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl = Get-RedirectedUrl -Uri 'https://www.trillian.im/get/windows/msi/'
}

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, 'v(\d+(?:\.\d+){3,})').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl = "https://www.trillian.im/changelog/windows/$($Context.CurrentState.Version.Split('.')[0..1] -join '.')/"
    }

    $Object1 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object1.SelectSingleNode("//div[@class='changes']/div[@class='release' and contains(text(), '$($Context.CurrentState.Version.Split('.')[0..1] -join '.') Build $($Context.CurrentState.Version.Split('.')[3])')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.InnerText, '([a-zA-Z]+\W+\d{1,2}\W+\d{4})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and -not $Node.HasClass('release'); $Node = $Node.NextSibling) {
        if ($Node.SelectSingleNode('./div[contains(@class, "tag")]')) {
          # Move the node to the beginning
          $TagNode = $Node.PrependChild($Node.RemoveChild($Node.SelectSingleNode('./div[contains(@class, "tag")]')))
          # Add brackets around badge text
          $TagNode.InnerHtml = "[$($TagNode.InnerText)] "
          # Make the nodes inline
          $TagNode.Name = 'span'
          $Node.SelectNodes('./div[@class="title"]').ForEach({ $_.Name = 'span' })
        }
        $Node
      }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
