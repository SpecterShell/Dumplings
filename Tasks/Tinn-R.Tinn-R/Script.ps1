param($Context)

$Object1 = curl -fsSLA $DumplingsInternetExplorerUserAgent 'https://tinn-r.org/update/new_version.txt' | Join-String -Separator "`n"

# Version
$Context.CurrentState.Version = [regex]::Match($Object1, '(\d{1}\.\d{2}\.\d{2}\.\d{2})(?=_(setup.exe|portable.zip))').Groups[1].Value

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version -replace '0+(?=\d)'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = ($Object1 | Split-LineEndings)[0].Trim()
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::Parse([regex]::Match($Object1, '(\d{2}-\w{3}-\d{4} \d{2}:\d{2})').Groups[1].Value, (Get-Culture -Name 'pt')) | ConvertTo-UtcDateTime -Id 'E. South America Standard Time'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = curl -fsSLA $DumplingsInternetExplorerUserAgent 'https://tinn-r.org/en/download' | Join-String -Separator "`n" | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//blockquote[contains(./h5/text(), '$($Context.CurrentState.RealVersion)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'blockquote'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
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
