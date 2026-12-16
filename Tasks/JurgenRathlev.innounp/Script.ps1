param($Context)

function Read-Installer {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'innounp.exe' | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted 'innounp.exe'
  # Version
  $Context.CurrentState.Version = $InstallerFile2 | Read-ProductVersionFromExe
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
}

$FolderPath = 'innounp-2/bin'

$Object1 = Invoke-GitHubApi -Uri "https://api.github.com/repos/jrathlev/InnoUnpacker-Windows-GUI/contents/${FolderPath}"
$VersionedFiles = foreach ($File in $Object1) {
  if ($File.type -ceq 'file' -and $File.name -match '^innounp-(?<Version>\d+(?:\.\d+)*)\.zip$') {
    [pscustomobject]@{
      File    = $File
      Version = [ChunkVersion]$Matches.Version
    }
  }
}
$LatestFile = $VersionedFiles | Sort-Object -Property Version -Bottom 1
if (-not $LatestFile) { throw "No versioned innounp ZIP file was found in '${FolderPath}'." }

$Path = $LatestFile.File.path
$Object2 = Invoke-GitHubApi -Uri "https://api.github.com/repos/jrathlev/InnoUnpacker-Windows-GUI/commits?path=${Path}&per_page=1"
if (-not $Object2) { throw "No commit was found for the selected innounp archive '${Path}'." }

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://raw.githubusercontent.com/jrathlev/InnoUnpacker-Windows-GUI/$($Object2[0].sha)/${Path}"
}

# Case 0: Force submitting the manifest
if ($Global:DumplingsPreference.Contains('Force')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Skip checking states'

  Read-Installer

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  Send-DumplingsTaskMessage -Context $Context -FollowLog
  Submit-DumplingsTaskManifest -Context $Context
  return
}

# Case 1: This is a new task
if ($Context.Status.Contains('New')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'New task'

  Read-Installer

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  return
}

# Case 2: The InstallerUrl is unchanged
if ($Context.CurrentState.Installer[0].InstallerUrl -eq $Context.LastState.Installer[0].InstallerUrl) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest"
  return
}

Read-Installer

# Case 3: The current state has an invalid version
if ([string]::IsNullOrWhiteSpace($Context.CurrentState.Version)) {
  throw 'The current state has an invalid version'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated|Rollbacked' {
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated|Rollbacked' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated|Rollbacked' {
    Submit-DumplingsTaskManifest -Context $Context
  }
}
