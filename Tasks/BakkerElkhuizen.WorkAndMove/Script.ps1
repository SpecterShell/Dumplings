param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = 'https://download.workandmove.com/public/winclient/msi/WorkAndMove.msi'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'Auto'
  ReadVersion = { param($Path) Import-DumplingsPlugin 'Installer.MSI'; Read-ProductVersionFromMsi -Path $Path }
}

if ($Result.NeedsMetadata) {
  try {
    $Object1 = (Invoke-WebRequest -Uri 'https://bakkerelkhuizen.gitbook.io/workandmove/work-and-move-coach/release-notes.md' | Read-ResponseContent) | ConvertFrom-Html

    $ReleaseNotesRow = $Object1.SelectSingleNode("//table/tbody/tr[td[1][normalize-space(.) = '$($Result.CandidateState.Version)']]")
    if ($ReleaseNotesRow) {
      $ReleaseNotesUrl = $ReleaseNotesRow.SelectSingleNode('./td[3]/a').Attributes['href'].Value

      # ReleaseTime
      $Result.CandidateState.ReleaseTime = [datetime]::ParseExact($ReleaseNotesRow.SelectSingleNode('./td[2]').InnerText.Trim(), 'dd-MM-yyyy', $null) | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotesUrl (en-GB)
      $Result.CandidateState.Locale += [ordered]@{
        Locale = 'en-GB'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl -replace '\.md$', ''
      }

      $Object2 = (Invoke-WebRequest -Uri $ReleaseNotesUrl | Read-ResponseContent) | Convert-MarkdownToHtml
      $ReleaseNotesTitleNode = $Object2.SelectSingleNode('./h1')
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -ne '#text' -and $Node.Name -ne 'blockquote' -and $Node.InnerText -notmatch '^Release notes of \d{2}-\d{2}-\d{4}$') { $Node }
      }

      # ReleaseNotes (en-GB)
      $Result.CandidateState.Locale += [ordered]@{
        Locale = 'en-GB'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-GB) for version $($Result.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

Complete-DumplingsTaskUpdate -Context $Context -Update $Result
