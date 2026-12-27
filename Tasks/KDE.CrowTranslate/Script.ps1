param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://apps.kde.org/crowtranslate/index.xml'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1[0].guid, '#(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1[0].artifacts.artifact.Where({ $_.platform -eq 'x86_64-windows-msvc' -and $_.location.src.EndsWith('.exe') }, 'First')[0].location.src
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $ReleaseNotesObject = $Object1[0].description.InnerXml | ConvertFrom-Html
    $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node -and -not $Node.SelectSingleNode('.//a[contains(@href, "download.kde.org")]'); $Node = $Node.NextSibling) { $Node }
    # ReleaseNotes (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
    }

    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Object1[0].link
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl | Rename-Item -NewName { "${_}.exe" } -PassThru | Select-Object -ExpandProperty 'FullName'
  # RealVersion
  Import-DumplingsPlugin 'Installer.NSIS'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromNSIS
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
