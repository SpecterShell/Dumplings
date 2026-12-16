param($Context)

$Prefix = 'https://eclipseclp.org/Distribution/Builds/'

$Object1 = Invoke-WebRequest -Uri "${Prefix}?C=N;O=D;V=1;F=0;P=*_*" | ConvertFrom-Html

$Version = $Object1.SelectSingleNode('/html/body/ul/li[2]/a').InnerText.Trim() -replace '/$'

# Version
$Context.CurrentState.Version = $Version -replace '_', ' #'
$MainVersion = $Version.Split('_')[0]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "${Prefix}${Version}/x86_64_nt/ECLiPSe_${Version}_x86_64_nt.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    $SubmissionOptions = [ordered]@{}
    if ($MainVersion -ne ($Context.Config.WinGetIdentifier.Split('.')[-2..-1] -join '.')) {
      $SubmissionOptions['WinGetNewPackageIdentifier'] = "Coninfer.ECLiPSeCLP.${MainVersion}"
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'PackageName'
        Value  = { $_ -replace '(\d+(?:\.\d+)+)', $MainVersion }
      }
    }
    Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions $SubmissionOptions
  }
}
