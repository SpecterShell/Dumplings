param($Context)

$ExportPythonVersions = Get-DumplingsTaskExport -From '#Python.Python' -Key 'PythonVersions'

# x86
$Object1 = $ExportPythonVersions.versions.Where({ $_.'install-for'.Contains('3.14-32') -and $_.'sort-version' -match '^\d+(?:\.\d+)+$' }, 'First')[0]
# x64
$Object2 = $ExportPythonVersions.versions.Where({ $_.'install-for'.Contains('3.14-64') -and $_.'sort-version' -match '^\d+(?:\.\d+)+$' }, 'First')[0]
# arm64
$Object3 = $ExportPythonVersions.versions.Where({ $_.'install-for'.Contains('3.14-arm64') -and $_.'sort-version' -match '^\d+(?:\.\d+)+$' }, 'First')[0]

if (@(@($Object1, $Object2, $Object3) | Sort-Object -Property { $_.'sort-version' } -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86: $($Object1.'sort-version'), x64: $($Object2.'sort-version'), arm64: $($Object3.'sort-version')"
  return
}

# Version
$Context.CurrentState.Version = $Object2.'sort-version'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'burn'
  InstallerUrl  = Join-Uri $Object1.url "python-$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'burn'
  InstallerUrl  = Join-Uri $Object2.url "python-$($Context.CurrentState.Version)-amd64.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'burn'
  InstallerUrl  = Join-Uri $Object3.url "python-$($Context.CurrentState.Version)-arm64.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = Join-Uri $Object1.url "python-$($Context.CurrentState.Version)-win32.zip"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = Join-Uri $Object2.url "python-$($Context.CurrentState.Version)-amd64.zip"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'arm64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = Join-Uri $Object3.url "python-$($Context.CurrentState.Version)-arm64.zip"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = "https://docs.python.org/release/$($TaskUpdate.CandidateState.Version)/whatsnew/changelog.html"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    $ReleaseNotesNode = $Object2.SelectSingleNode("//*[@id='python-$($TaskUpdate.CandidateState.Version.Replace('.', '-'))-final']")

    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match(
      $ReleaseNotesNode.SelectSingleNode('./p[1]//text()').InnerText,
      '(\d{4}-\d{1,2}-\d{1,2})'
    ).Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotes (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = ($ReleaseNotesNode.SelectNodes('./p[1]/following-sibling::node()') | Get-TextContent | Format-Text).Replace('¶', '')
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
