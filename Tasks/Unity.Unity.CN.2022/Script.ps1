param($Context)

$ExportUnityCNApps = Get-DumplingsTaskExport -From '#Unity.Unity.CN' -Key 'UnityCNApps'

$Object1 = $ExportUnityCNApps.official.Where({ $_.version.StartsWith('2022.') }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.version
$OriginalVersion = $Context.CurrentState.Version -replace 'c\d+$'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.downloadUrl
  ProductCode  = "Unity $($Context.CurrentState.Version)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = "https://unity.com/releases/editor/whats-new/$($OriginalVersion -creplace 'f\d+', '')"
    }

    # Documentations
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'Documentations'
      Value  = @(
        @{
          DocumentLabel = 'Unity User Manual'
          DocumentUrl   = "https://docs.unity3d.com/$($OriginalVersion.Split('.')[0..1] -join '.')/Documentation/Manual/"
        }
      )
    }
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'Documentations'
      Value  = @(
        [ordered]@{
          DocumentLabel = 'Unity 用户手册'
          DocumentUrl   = "https://docs.unity3d.com/$($OriginalVersion.Split('.')[0..1] -join '.')/Documentation/Manual/"
          # DocumentUrl   = "https://docs.unity3d.com/cn/$($OriginalVersion.Split('.')[0..1] -join '.')/Manual/"
        }
      )
    }

  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Query = @'
{
  getUnityReleases(
    stream: [TECH, LTS]
    platform: WINDOWS
    architecture: [X86_64, ARM64]
    version: "2022"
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
    $Object2 = (Invoke-RestMethod -Uri 'https://live-platform-api.prd.ld.unity3d.com/graphql' -Method Post -Body (@{ query = $Query } | ConvertTo-Json -Compress) -ContentType 'application/json').data.getUnityReleases.edges.Where({ $_.node.version -eq $OriginalVersion }, 'First')[0].node

    # ReleaseNotes (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = Invoke-RestMethod -Uri $Object2.releaseNotes.url | Convert-MarkdownToHtml | Get-TextContent | Format-Text
    }

  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
