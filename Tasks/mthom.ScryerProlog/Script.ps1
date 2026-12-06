param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.scryer.pl/'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Content, 'The latest version of Scryer Prolog is\s*<strong>(\d+(?:\.\d+)+)</strong>').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = [regex]::Match($Object1.Content, 'href="(https://scryerprologrelease\.blob\.core\.windows\.net/[^"]*windows[^"]*\.zip)"').Groups[1].Value | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  # ReleaseNotesUrl
  $Context.CurrentState.Locale += [ordered]@{
    Key   = 'ReleaseNotesUrl'
    Value = 'https://github.com/mthom/scryer-prolog/releases'
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
