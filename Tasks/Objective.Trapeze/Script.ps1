param($Context)

# x86
$Object1 = Invoke-RestMethod -Uri 'https://s3-ap-southeast-2.amazonaws.com/trapezedownload.objective.com/Objective_Trapeze_x86.json'

# x64
$Object2 = Invoke-RestMethod -Uri 'https://s3-ap-southeast-2.amazonaws.com/trapezedownload.objective.com/Objective_Trapeze_x64.json'

if ($Object1.Details.Version -ne $Object2.Details.Version) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.Details.Version)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object2.Details.Version)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object2.Details.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = 'https://s3-ap-southeast-2.amazonaws.com/trapezedownload.objective.com/Objective_Trapeze_x86.msi'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = 'https://s3-ap-southeast-2.amazonaws.com/trapezedownload.objective.com/Objective_Trapeze_x64.msi'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object2.Details.Date | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://s3.ap-southeast-2.amazonaws.com/trapezedownload.objective.com/release-notes.html' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h2[contains(text(), 'Version $($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime ??= [regex]::Match($ReleaseNotesTitleNode.InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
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
