param($Context)

$BaseUrl = 'https://mediaarea.net/download/binary/rawcooked/'
$Object1 = Invoke-WebRequest -Uri $BaseUrl
$Versions = [regex]::Matches($Object1.Content, 'href="(\d+(?:\.\d+)+)/"') |
  ForEach-Object { $_.Groups[1].Value } |
  Sort-Object -Unique -Property { [version]$_ } -Descending

$SelectedVersion = $null
$InstallerUrl = $null
foreach ($CandidateVersion in $Versions) {
  $CandidateUrl = "${BaseUrl}${CandidateVersion}/RAWcooked_CLI_${CandidateVersion}_Windows_x64.zip"
  try {
    $null = Invoke-WebRequest -Uri $CandidateUrl -Method Head
    $SelectedVersion = $CandidateVersion
    $InstallerUrl = $CandidateUrl
    break
  } catch {
    if ($_.Exception.Response -and $_.Exception.Response.StatusCode.value__ -eq 404) {
      continue
    }
    throw
  }
}

if (-not $SelectedVersion) {
  throw "Could not find a Windows x64 CLI archive under $BaseUrl"
}

# Version
$Context.CurrentState.Version = $SelectedVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $InstallerUrl
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    $Object2 = [System.IO.StreamReader]::new((Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/MediaArea/RAWcooked/main/History_CLI.txt').RawContentStream)

    while (-not $Object2.EndOfStream) {
      $String = $Object2.ReadLine()
      if ($String.Contains("Version $($Update.CandidateState.Version)")) {
        try {
          # ReleaseTime
          $Update.CandidateState.ReleaseTime = [regex]::Match($String, '(\d{4}-\d{1,2}-\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
        } catch {
          Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Update.CandidateState.Version)"
        }
        $null = $Object2.ReadLine()
        break
      }
    }
    if (-not $Object2.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $Object2.EndOfStream) {
        $String = $Object2.ReadLine()
        if ($String -notmatch '^Version [\d\.]+') {
          $ReleaseNotesObjects.Add($String)
        } else {
          break
        }
      }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObjects | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
