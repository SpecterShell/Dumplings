param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://download-center.pcon-solutions.com/index.php?rest_route=/wp/v2/posts/933'
$Links = $Object1.content.rendered | Get-EmbeddedLinks

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.title.rendered, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Links.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Links.Where({ try { $_.href.EndsWith('.pdf') -and $_.href.Contains('History') } catch {} }, 'First')[0].href
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
