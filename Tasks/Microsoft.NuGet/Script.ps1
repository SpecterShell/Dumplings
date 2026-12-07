param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://dist.nuget.org/index.json').artifacts.Where({ $_.name -eq 'win-x86-commandline' }, 'First')[0].versions.Where({ $_.displayName -eq 'nuget.exe - recommended latest' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
# The API may not contain the version-specific entry, so we need to construct the URL manually
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://dist.nuget.org/win-x86-commandline/v$($Context.CurrentState.Version)/nuget.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.releasedate.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl | Rename-Item -NewName { "${_}.exe" } -PassThru | Select-Object -ExpandProperty 'FullName'
  # AppsAndFeaturesEntries
  $TaskUpdate.CandidateState.Installer[0].AppsAndFeaturesEntries = @(
    [ordered]@{
      DisplayName    = 'NuGet CLI'
      DisplayVersion = $InstallerFile | Read-FileVersionFromExe
    }
  )

  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $null
    }

    $Object3 = Invoke-RestMethod -Uri "https://raw.githubusercontent.com/NuGet/docs.microsoft.com-nuget/HEAD/docs/release-notes/NuGet-$($TaskUpdate.CandidateState.Version.Split('.')[0..1] -join '.').md" | Convert-MarkdownToHtml

    # ReleaseNotes (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object3.SelectNodes('/h2[2]|/h2[2]/following-sibling::node()') | Get-TextContent | Format-Text
    }

    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = "https://learn.microsoft.com/nuget/release-notes/nuget-$($TaskUpdate.CandidateState.Version.Split('.')[0..1] -join '.')"
    }

    # ReleaseNotesUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://learn.microsoft.com/zh-cn/nuget/release-notes/nuget-$($TaskUpdate.CandidateState.Version.Split('.')[0..1] -join '.')"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
