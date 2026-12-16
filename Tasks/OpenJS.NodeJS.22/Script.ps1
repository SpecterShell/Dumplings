param($Context)

$ExportNodeJSReleases = Get-DumplingsTaskExport -From '#OpenJS.NodeJS' -Key 'NodeJSReleases'

$Object1 = $ExportNodeJSReleases |
  Where-Object -FilterScript { $_.version.StartsWith('v22.') -and $_.version -notmatch 'alpha|beta|rc' } |
  # Sort-Object -Property { [ChunkVersion]($_.version) } |
  Select-Object -First 1

# Version
$Context.CurrentState.Version = $Object1.version -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'wix'
  InstallerUrl  = "https://nodejs.org/dist/v$($Context.CurrentState.Version)/node-v$($Context.CurrentState.Version)-x86.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = "https://nodejs.org/dist/v$($Context.CurrentState.Version)/node-v$($Context.CurrentState.Version)-x64.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'wix'
  InstallerUrl  = "https://nodejs.org/dist/v$($Context.CurrentState.Version)/node-v$($Context.CurrentState.Version)-arm64.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x86'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  InstallerUrl         = "https://nodejs.org/dist/v$($Context.CurrentState.Version)/node-v$($Context.CurrentState.Version)-win-x86.zip"
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath     = "node-v$($Context.CurrentState.Version)-win-x86/node.exe"
      PortableCommandAlias = 'node'
    }
  )
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  InstallerUrl         = "https://nodejs.org/dist/v$($Context.CurrentState.Version)/node-v$($Context.CurrentState.Version)-win-x64.zip"
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath     = "node-v$($Context.CurrentState.Version)-win-x64/node.exe"
      PortableCommandAlias = 'node'
    }
  )
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'arm64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  InstallerUrl         = "https://nodejs.org/dist/v$($Context.CurrentState.Version)/node-v$($Context.CurrentState.Version)-win-arm64.zip"
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath     = "node-v$($Context.CurrentState.Version)-win-arm64/node.exe"
      PortableCommandAlias = 'node'
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.date | Get-Date -Format 'yyyy-MM-dd'

    # Documentations (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'Documentations'
      Value  = @(
        [ordered]@{
          DocumentLabel = 'Learn'
          DocumentUrl   = 'https://nodejs.org/learn/'
        }
        [ordered]@{
          DocumentLabel = 'Documentation'
          DocumentUrl   = "https://nodejs.org/docs/v$($TaskUpdate.CandidateState.Version)/api/"
        }
        [ordered]@{
          DocumentLabel = 'About'
          DocumentUrl   = 'https://nodejs.org/about/'
        }
      )
    }

    # Documentations (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'Documentations'
      Value  = @(
        [ordered]@{
          DocumentLabel = '学习'
          DocumentUrl   = 'https://nodejs.org/zh-cn/learn/'
        }
        [ordered]@{
          DocumentLabel = '文档'
          DocumentUrl   = "https://nodejs.org/docs/v$($TaskUpdate.CandidateState.Version)/api/"
        }
        [ordered]@{
          DocumentLabel = '关于'
          DocumentUrl   = 'https://nodejs.org/zh-cn/about/'
        }
      )
    }

    # LicenseUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'LicenseUrl'
      Value  = "https://github.com/nodejs/node/blob/v$($TaskUpdate.CandidateState.Version)/LICENSE"
    }

    # PublisherSupportUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'PublisherSupportUrl'
      Value  = "https://github.com/nodejs/node/blob/v$($TaskUpdate.CandidateState.Version)/.github/SUPPORT.md"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://github.com/nodejs/node/releases"
    }

    $Object2 = Invoke-GitHubApi -Uri "https://api.github.com/repos/nodejs/node/releases/tags/v$($TaskUpdate.CandidateState.Version)"

    if (-not [string]::IsNullOrWhiteSpace($Object2.body)) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object2.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://github.com/nodejs/node/releases/tag/v$($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
