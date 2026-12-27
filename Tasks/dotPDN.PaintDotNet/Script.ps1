param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/paintdotnet/release/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += $InstallerX64 = [ordered]@{
  Architecture         = 'x64'
  NestedInstallerType  = 'exe'
  InstallerUrl         = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name -match 'install' -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = "paint.net.$($Context.CurrentState.Version).install.x64.exe" })
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  NestedInstallerType  = 'wix'
  InstallerUrl         = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name -match 'winmsi' -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = "PaintDotNet.x64.msi" })
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  NestedInstallerType = 'portable'
  InstallerUrl        = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name -match 'portable' -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += $InstallerARM64 = [ordered]@{
  Architecture         = 'arm64'
  NestedInstallerType  = 'exe'
  InstallerUrl         = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name -match 'install' -and $_.name.Contains('arm64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = "paint.net.$($Context.CurrentState.Version).install.arm64.exe" })
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'arm64'
  NestedInstallerType  = 'wix'
  InstallerUrl         = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name -match 'winmsi' -and $_.name.Contains('arm64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = 'PaintDotNet.arm64.msi' })
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'arm64'
  NestedInstallerType = 'portable'
  InstallerUrl        = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name -match 'portable' -and $_.name.Contains('arm64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$InstallerX64.InstallerUrl] = $InstallerFileX64 = Get-TempFile -Uri $InstallerX64.InstallerUrl
  $InstallerFileX642 = $InstallerFileX64 | Expand-TempArchive -CollisionAction Rename | Join-Path -ChildPath $InstallerX64.NestedInstallerFiles[0].RelativeFilePath
  $InstallerFileX642Extracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileX642Extracted}" $InstallerFileX642 'x64\PaintDotNet_x64.msi' | Out-Host
  $InstallerFileX643 = Join-Path $InstallerFileX642Extracted 'PaintDotNet_x64.msi'
  # AppsAndFeaturesEntries + ProductCode
  Import-DumplingsPlugin 'Installer.MSI'
  $InstallerX64['AppsAndFeaturesEntries'] = @(
    [ordered]@{
      ProductCode   = $InstallerX64['ProductCode'] = $InstallerFileX643 | Read-ProductCodeFromMsi
      UpgradeCode   = $InstallerFileX643 | Read-UpgradeCodeFromMsi
      InstallerType = 'wix'
    }
  )
  Remove-Item -Path $InstallerFileX642Extracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'

  $Context.InstallerFiles[$InstallerARM64.InstallerUrl] = $InstallerFileARM64 = Get-TempFile -Uri $InstallerARM64.InstallerUrl
  $InstallerFileARM642 = $InstallerFileARM64 | Expand-TempArchive -CollisionAction Rename | Join-Path -ChildPath $InstallerARM64.NestedInstallerFiles[0].RelativeFilePath
  $InstallerFileARM642Extracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileARM642Extracted}" $InstallerFileARM642 'arm64\PaintDotNet_arm64.msi' | Out-Host
  $InstallerFileARM643 = Join-Path $InstallerFileARM642Extracted 'PaintDotNet_arm64.msi'
  # AppsAndFeaturesEntries + ProductCode
  $InstallerARM64['AppsAndFeaturesEntries'] = @(
    [ordered]@{
      ProductCode   = $InstallerARM64['ProductCode'] = $InstallerFileARM643 | Read-ProductCodeFromMsi
      UpgradeCode   = $InstallerFileARM643 | Read-UpgradeCodeFromMsi
      InstallerType = 'wix'
    }
  )
  Remove-Item -Path $InstallerFileARM642Extracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'

  try {
    $Object2 = [System.IO.StringReader]::new((Invoke-WebRequest -Uri 'https://getpaint.net/roadmap.html' | ConvertFrom-Html | Get-TextContent))

    while ($Object2.Peek() -ne -1) {
      $String = $Object2.ReadLine()
      if ($String -match "^Paint\.NET $([regex]::Escape($TaskUpdate.CandidateState.Version))") {
        try {
          # ReleaseTime
          $TaskUpdate.CandidateState.ReleaseTime ??= [datetime]::ParseExact(
            [regex]::Match($String, '([a-zA-Z]+\W+\d{1,2}(st|nd|rd|th)\W+20\d{2})').Groups[1].Value,
            # "[string[]]" is needed here to convert "array" object to string array
            [string[]]@(
              "MMMM d'st', yyyy",
              "MMMM d'nd', yyyy",
              "MMMM d'rd', yyyy",
              "MMMM d'th', yyyy"
            ),
            (Get-Culture -Name 'en-US'),
            [System.Globalization.DateTimeStyles]::None
          ).ToString('yyyy-MM-dd')
        } catch {
          Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($TaskUpdate.CandidateState.Version)"
        }
        break
      }
    }
    if ($Object2.Peek() -ne -1) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while ($Object2.Peek() -ne -1) {
        $String = $Object2.ReadLine()
        if ($String -notmatch '^Paint\.NET (\d+(?:\.\d+)+)') {
          $ReleaseNotesObjects.Add($String)
        } else {
          break
        }
      }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObjects | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }

    $Object2.Close()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
