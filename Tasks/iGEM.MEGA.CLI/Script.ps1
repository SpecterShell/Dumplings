param($Context)

# x86
$Object1 = (Invoke-RestMethod -Uri 'https://www.megasoftware.net/current_release/').Where({ $_.app_name -eq 'MEGA X' -and $_.interface -eq 'Command Line (CC)' -and $_.operating_system -eq 'windows' -and $_.cpu_arch -eq '32' -and $_.release_type -eq 'stable' }, 'First')[0]
$VersionX86 = "$($Object1.major).$($Object1.minor).$($Object1.release_number)"
# x64
$Object2 = (Invoke-RestMethod -Uri 'https://www.megasoftware.net/current_release/').Where({ $_.app_name -eq 'MEGA X' -and $_.interface -eq 'Command Line (CC)' -and $_.operating_system -eq 'windows' -and $_.cpu_arch -eq '64' -and $_.release_type -eq 'stable' }, 'First')[0]
$VersionX64 = "$($Object2.major).$($Object2.minor).$($Object2.release_number)"

if ($VersionX86 -ne $VersionX64) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: ${VersionX86}"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${VersionX64}"
  Write-DumplingsTaskLog -Context $Context -Level Error -Message 'Inconsistent versions detected'
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://www.megasoftware.net/releases/MEGA_CC_$($Context.CurrentState.Version)_win32_setup.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://www.megasoftware.net/releases/MEGA_CC_$($Context.CurrentState.Version)_win64_setup.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    try {
      $Object2 = Invoke-WebRequest -Uri 'https://megasoftware.net/history' | ConvertFrom-Html

      $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[@class='qi-question' and contains(., '$($Context.CurrentState.Version)')]")
      if ($ReleaseNotesTitleNode) {
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::div[@class="qi-answer"]') | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    if ($Context.CurrentState.Version.Split('.')[0] -ne $Context.Config.WinGetIdentifier.Split('.')[-1]) {
      Write-DumplingsTaskLog -Context $Context -Level Error -Message 'Major version update. The WinGet package needs to be updated'
    } else {
      Submit-DumplingsTaskManifest -Context $Context
    }
  }
}
