param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.raidrive.com/update/check' -Method Post -Body (
  @{
    product   = 'RaiDrive.Managed'
    plan      = ''
    version   = $Context.Status.Contains('New') ? '2023.9.209.1' : $Context.LastState.Version
    createdAt = Get-Date -Format 'yyyy-MM-dd'
  } | ConvertTo-Json -Compress
) -ContentType 'application/json; charset=utf-8'

# Version
$Context.CurrentState.Version = $Object1.LatestVersion

# Installer
$Context.CurrentState.Installer += $InstallerExeX86 = [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'exe'
  InstallerUrl  = "https://app.raidrive.com/download/raidrive/release/RaiDrive_$($Context.CurrentState.Version)_x86.exe"
}
$Context.CurrentState.Installer += $InstallerExeX64 = [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = "https://app.raidrive.com/download/raidrive/release/RaiDrive_$($Context.CurrentState.Version)_x64.exe"
}
$Context.CurrentState.Installer += $InstallerExeArm64 = [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'exe'
  InstallerUrl  = "https://app.raidrive.com/download/raidrive/release/RaiDrive_$($Context.CurrentState.Version)_arm64.exe"
}
$Context.CurrentState.Installer += $InstallerMsiX86 = [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'msi'
  InstallerUrl  = "https://app.raidrive.com/download/raidrive/release/RaiDrive_$($Context.CurrentState.Version)_x86.msi"
}
$Context.CurrentState.Installer += $InstallerMsiX64 = [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msi'
  InstallerUrl  = "https://app.raidrive.com/download/raidrive/release/RaiDrive_$($Context.CurrentState.Version)_x64.msi"
}
$Context.CurrentState.Installer += $InstallerMsiArm64 = [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'msi'
  InstallerUrl  = "https://app.raidrive.com/download/raidrive/release/RaiDrive_$($Context.CurrentState.Version)_arm64.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.ReleaseDate | ConvertTo-UtcDateTime -Id 'UTC'
  } catch {
    Write-DumplingsTaskLog -Context $Context -Level Error -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.raidrive.com/update/' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//main/div[contains(@class, 'container')]/div[contains(@class, 'container')]/div[contains(., 'RaiDrive $($Context.CurrentState.Version -replace '\.1$')')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and -not ($Node.Attributes.Contains('class') -and $Node.Attributes['class'].Value -match 'h3|small'); $Node = $Node.NextSibling) { $Node }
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
