param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.rarlab.com/download.htm'

$Link = $Object1.Links.Where({ try { $_.href -match 'winrar-x64-\d+\.exe$' } catch {} }, 'First')[0]

# Version
$Context.CurrentState.Version = [regex]::Match($Link.outerHTML, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'en'
  Architecture    = 'x64'
  InstallerUrl    = Join-Uri 'https://www.rarlab.com' $Link.href
}

$Object1.Links |
  ForEach-Object -Process { try { @{Value = $_.href; Match = [regex]::Match($_.href, "^.+winrar-x64-$($Context.CurrentState.Version.Replace('.', ''))(.+)\.exe$") } } catch {} } |
  Where-Object -FilterScript { $_.Match.Success } |
  ForEach-Object -Process {
    $Context.CurrentState.Installer += [ordered]@{
      InstallerLocale = $Context.Config.LocaleMapper.Contains($_.Match.Groups[1].Value) ? $Context.Config.LocaleMapper[$_.Match.Groups[1].Value] : $_.Match.Groups[1].Value
      Architecture    = 'x64'
      InstallerUrl    = Join-Uri 'https://www.rarlab.com' $_.Value
    }
  }

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.win-rar.com/whatsnew.html' | ConvertFrom-Html
    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h2[contains(text(), 'Version $($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::pre[1]').InnerText | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
$HasEnoughInstallers = $TaskUpdate.CandidateState.Installer.Count -ge 15
$SubmissionOptions = [ordered]@{}
if ('Changed' -in $TaskUpdate.StatusFlags -and 'Updated' -notin $TaskUpdate.StatusFlags) {
  $SubmissionOptions['IgnorePRCheck'] = $true
}
if ($TaskUpdate.ShouldMessage -and $HasEnoughInstallers) {
  Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -ForceSubmit:(-not $TaskUpdate.ShouldSubmit) -SubmissionOptions $SubmissionOptions
} else {
  Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -SkipSubmit
  if ($TaskUpdate.ShouldMessage) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "Only $($TaskUpdate.CandidateState.Installer.Count) installer(s) found, waiting for more before submitting."
  }
}
