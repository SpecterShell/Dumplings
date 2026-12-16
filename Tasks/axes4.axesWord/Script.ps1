param($Context)

$ExportAxes4DownloadPage = Get-DumplingsTaskExport -From '#axes4' -Key 'Axes4DownloadPage'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportAxes4DownloadPage.Links.Where({ try { $_.href.Contains('axesWord') -and $_.href -match 'Setup' -and $_.OuterHTML -notmatch 'beta' } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:_\d+)+)').Groups[1].Value.Replace('_', '.')

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    # $TaskUpdate.CandidateState.Locale += [ordered]@{
    #   Locale = 'en-US'
    #   Key    = 'ReleaseNotesUrl'
    #   Value  = 'https://support.axes4.com/hc/sections/7371797383698'
    # }

    $ReleaseNotesUrl = 'https://support.axes4.com/hc/en-us/sections/7371797383698-Release-Notes'
    $Object1 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html
    $ReleaseNotesUrlNode = $Object1.SelectSingleNode("//ul[contains(@class, 'article-list')]//a[contains(., '$($TaskUpdate.CandidateState.Version -replace '(\.0+)+$')')]")

    if ($ReleaseNotesUrlNode) {
      $ReleaseNotesUrl = Join-Uri $ReleaseNotesUrl $ReleaseNotesUrlNode.Attributes['href'].Value
      # ReleaseNotesUrl (en-US)
      # $TaskUpdate.CandidateState.Locale += [ordered]@{
      #   Locale = 'en-US'
      #   Key    = 'ReleaseNotesUrl'
      #   Value  = $ReleaseNotesUrl -replace '/en-us/', '/' -replace '(?<=articles/\d+)-.+'
      # }

      $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

      $ReleaseNotesNode = $Object3.SelectSingleNode("//div[@class='article-body']")
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesNode.ChildNodes[0]; $Node -and -not ($Node.Name -eq 'h2' -and $Node.InnerText.Contains('Download')); $Node = $Node.NextSibling) {
        if ($Node.InnerText -match 'Release date') {
          $Node = $Node.SelectSingleNode('./following-sibling::h2/preceding-sibling::node()[1]')
        } else {
          $Node
        }
      }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl (en-US) and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
