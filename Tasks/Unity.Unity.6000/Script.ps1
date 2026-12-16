param($Context)

$Query = @'
{
  getUnityReleases(
    stream: [SUPPORTED, TECH, LTS]
    platform: WINDOWS
    architecture: [X86_64, ARM64]
    version: "6000"
  ) {
    edges {
      node {
        version
        releaseDate
        releaseNotes {
          url
        }
        downloads {
          ... on UnityReleaseHubDownload {
            url
            architecture
            modules {
              url
              id
            }
          }
        }
      }
    }
  }
}
'@

$Object1 = (Invoke-RestMethod -Uri 'https://live-platform-api.prd.ld.unity3d.com/graphql' -Method Post -Body (@{ query = $Query } | ConvertTo-Json -Compress) -ContentType 'application/json').data.getUnityReleases.edges | Sort-Object -Property { [ChunkVersion]$_.node.version } -Bottom 1 | Select-Object -ExpandProperty node

# Version
$Context.CurrentState.Version = $Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.downloads.Where({ $_.architecture -eq 'X86_64' }, 'First')[0].url
  ProductCode  = "Unity $($Version)"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object1.downloads.Where({ $_.architecture -eq 'ARM64' }, 'First')[0].url
  ProductCode  = "Unity $($Version)"
}

# # Modules
# $Context.CurrentState.Modules = [ordered]@{}
# foreach ($Module in $Object1.downloads.Where({ $_.architecture -eq 'X86_64' }, 'First')[0].modules) {
#   $Context.CurrentState.Modules[$Module.id] = $Module.url
# }

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Object1.releaseDate.ToUniversalTime()

      # ReleaseNotesUrl
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = "https://unity.com/releases/editor/whats-new/$($Version -creplace 'f\d+', '')"
      }

      # Documentations
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'Documentations'
        Value  = @(
          @{
            DocumentLabel = 'Unity User Manual'
            DocumentUrl   = "https://docs.unity3d.com/$($Version.Split('.')[0..1] -join '.')/Documentation/Manual/"
          }
        )
      }
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'Documentations'
        Value  = @(
          [ordered]@{
            DocumentLabel = 'Unity 用户手册'
            DocumentUrl   = "https://docs.unity3d.com/$($Version.Split('.')[0..1] -join '.')/Documentation/Manual/"
            # DocumentUrl   = "https://docs.unity3d.com/cn/$($Version.Split('.')[0..1] -join '.')/Manual/"
          }
        )
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    try {
      # $OldLocale = $Context.CurrentState.Locale
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = Invoke-RestMethod -Uri $Object1.releaseNotes.url | Convert-MarkdownToHtml | Get-TextContent | Format-Text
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
    Submit-DumplingsTaskManifest -Context $Context

    # # Also submit manifests for sub modules
    # $OldWinGetIdentifier = $Context.Config.WinGetIdentifier
    # $Context.CurrentState.Locale = $OldLocale
    # foreach ($KVP in $Context.Config.WinGetIdentifierModules.GetEnumerator()) {
    #   Write-DumplingsTaskLog -Context $Context -Level Info -Message "Handling $($KVP.Value)..."
    #   $Context.Config.WinGetIdentifier = $KVP.Value
    #   $Context.CurrentState.Installer = @(
    #     [ordered]@{
    #       InstallerUrl = $Context.CurrentState.Modules[$KVP.Key]
    #       Dependencies = [ordered]@{
    #         PackageDependencies = @(
    #           [ordered]@{
    #             PackageIdentifier = $OldWinGetIdentifier
    #             MinimumVersion    = $Context.CurrentState.Version
    #           }
    #         )
    #       }
    #     }
    #   )
    #   try {
    #     Submit-DumplingsTaskManifest -Context $Context
    #   } catch {
    #     Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    #   }
    # }
  }
}
