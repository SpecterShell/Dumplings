param($Context)

# Version
$Context.CurrentState.Version = [regex]::Match((Invoke-RestMethod -Uri 'https://antibody-software.com/files/WizFileversion.php'), '(?m)^VERSION=(.+)$').Groups[1].Value.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://antibody-software.com/files/wizfile_$($Context.CurrentState.Version.Replace('.', '_'))_setup.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object1 = Invoke-WebRequest -Uri 'https://antibody-software.com/wizfile/whats-new' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object1.SelectSingleNode("//div[@class='blog-content']/h4[contains(./text(), 'WizFile $($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.SelectSingleNode('./span/text()').InnerText, '\((\d{1,2}\W+[a-zA-Z]+\W+\d{4})\)').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h4'; $Node = $Node.NextSibling) { $Node }
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

if ($TaskUpdate.ShouldSubmit -and $TaskUpdate.LastState -and $TaskUpdate.LastState.Version) {
  $ArchiveState = Copy-DumplingsTaskConfiguration $TaskUpdate.LastState
  $ArchiveState.Installer = @(
    [ordered]@{
      InstallerUrl = "https://antibody-software.com/files/archive/wizfile_$($TaskUpdate.LastState.Version.Replace('.', '_'))_setup.exe"
    }
  )
  Add-DumplingsTask `
    -Name "$($Context.Name)#archive-$($TaskUpdate.LastState.Version)" `
    -Type 'PackageTask' `
    -Config $Context.Config `
    -InitialState $ArchiveState `
    -LastState $TaskUpdate.LastState `
    -DependsOn @($Context.Name) `
    -ScriptBlock {
      param($Context)
      try {
        Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions @{ IgnorePRCheck = $true; HistoricalUpdate = $true }
      } catch {
        Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
      }
    }
}
