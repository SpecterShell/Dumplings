param($Context)

$Prefix = 'https://eclipseclp.org/Distribution/Builds/'

$Object1 = Invoke-WebRequest -Uri "${Prefix}?C=N;O=D;V=1;F=0;P=*_*" | ConvertFrom-Html

$Version = $null
$InstallerUrl = $null
foreach ($Node in $Object1.SelectNodes('/html/body/ul/li[position()>1]/a')) {
  $CandidateVersion = $Node.InnerText.Trim() -replace '/$'
  $CandidateUrl = "${Prefix}${CandidateVersion}/x86_64_nt/ECLiPSe_${CandidateVersion}_x86_64_nt.exe"
  try {
    $null = Invoke-WebRequest -Uri $CandidateUrl -Method Head -ErrorAction Stop
    $Version = $CandidateVersion
    $InstallerUrl = $CandidateUrl
    break
  } catch {
    if ($_.Exception.Response.StatusCode.value__ -eq 404) {
      continue
    }
    throw
  }
}
if ([string]::IsNullOrWhiteSpace($Version)) {
  throw 'No ECLiPSe build with Windows x86_64_nt installer found.'
}

# Version
$Context.CurrentState.Version = $Version -replace '_', ' #'
$MainVersion = $Version.Split('_')[0]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  # PackageName
  $Context.CurrentState.Locale += [ordered]@{
    Key   = 'PackageName'
    Value = "ECLiPSe Constraint Logic Programming System Version ${MainVersion}"
  }
}

$SubmissionOptions = [ordered]@{}
if ($MainVersion -ne ($Context.Config.WinGetIdentifier.Split('.')[-2..-1] -join '.')) {
  $SubmissionOptions['WinGetNewPackageIdentifier'] = "Coninfer.ECLiPSeCLP.${MainVersion}"
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState -SubmissionOptions $SubmissionOptions
