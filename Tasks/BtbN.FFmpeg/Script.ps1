param($Context)

$TargetDate = (Get-Date -AsUTC).AddDays(1).ToString('yyyy-MM-01').ToDateTime($null).AddDays(-1)

$Object1 = (Invoke-GitHubApi -Uri "https://api.github.com/repos/FFmpeg-Builds/FFmpeg-Builds/releases").Where({ $_.tag_name.Contains($TargetDate.ToString('yyyy-MM-dd')) }, 'First')

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^autobuild-'

# Installer
$Asset = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name.Contains('win64') -and $_.name -match '-gpl' -and $_.name -notmatch 'shared' -and $_.name -match 'N-' }, 'First')
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerUrl         = $Asset.browser_download_url | ConvertTo-UnescapedUri
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath     = "$($Asset.name | Split-Path -LeafBase)\bin\ffmpeg.exe"
      PortableCommandAlias = 'ffmpeg'
    }
    [ordered]@{
      RelativeFilePath     = "$($Asset.name | Split-Path -LeafBase)\bin\ffplay.exe"
      PortableCommandAlias = 'ffplay'
    }
    [ordered]@{
      RelativeFilePath     = "$($Asset.name | Split-Path -LeafBase)\bin\ffprobe.exe"
      PortableCommandAlias = 'ffprobe'
    }
  )
}
$Asset = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name.Contains('winarm64') -and $_.name.Contains('-gpl') -and -not $_.name.Contains('shared') -and $_.name.Contains('N-') }, 'First')
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'arm64'
  InstallerUrl         = $Asset.browser_download_url | ConvertTo-UnescapedUri
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath     = "$($Asset.name | Split-Path -LeafBase)\bin\ffmpeg.exe"
      PortableCommandAlias = 'ffmpeg'
    }
    [ordered]@{
      RelativeFilePath     = "$($Asset.name | Split-Path -LeafBase)\bin\ffplay.exe"
      PortableCommandAlias = 'ffplay'
    }
    [ordered]@{
      RelativeFilePath     = "$($Asset.name | Split-Path -LeafBase)\bin\ffprobe.exe"
      PortableCommandAlias = 'ffprobe'
    }
  )
}

$FanoutUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($FanoutUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

      # ReleaseNotesUrl (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $Object1.html_url
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
    $Context.MessageEnabled = $false
  }
  'Updated' {
    foreach ($License in @('GPL', 'LGPL')) {
      foreach ($Shared in @($false, $true)) {
        foreach ($Branch in @('master', '8.1', '9.1')) {
          $TargetIdentifier = "BtbN.FFmpeg.${License}$($Shared ? '.Shared' : '')$($Branch -eq 'master' ? '' : ".${Branch}")"

          $Asset = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name.Contains('win64') -and $_.name.Contains("-$($License.ToLower())") -and ($Shared -eq $_.name.Contains('shared')) -and ($Branch -eq 'master' ? $_.name.Contains('N-') : $_.name.Contains("n${Branch}")) }, 'First')
          $Context.CurrentState.RealVersion = $Branch -eq 'master' ? "$([regex]::Match($Asset.name, '(N-\d+-[a-zA-Z0-9]+)').Groups[1].Value)-$($TargetDate.ToString('yyyyMMdd'))" : "$([regex]::Match($Asset.name, '-n(\d+(?:\.\d+)+)').Groups[1].Value)-$($TargetDate.ToString('yyyyMMdd'))"
          $Context.CurrentState.Installer = @(
            [ordered]@{
              Architecture         = 'x64'
              InstallerUrl         = $Asset.browser_download_url | ConvertTo-UnescapedUri
              NestedInstallerFiles = @(
                [ordered]@{
                  RelativeFilePath     = "$($Asset.name | Split-Path -LeafBase)\bin\ffmpeg.exe"
                  PortableCommandAlias = 'ffmpeg'
                }
                [ordered]@{
                  RelativeFilePath     = "$($Asset.name | Split-Path -LeafBase)\bin\ffplay.exe"
                  PortableCommandAlias = 'ffplay'
                }
                [ordered]@{
                  RelativeFilePath     = "$($Asset.name | Split-Path -LeafBase)\bin\ffprobe.exe"
                  PortableCommandAlias = 'ffprobe'
                }
              )
            }
          )

          $Asset = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name.Contains('winarm64') -and $_.name.Contains("-$($License.ToLower())") -and ($Shared -eq $_.name.Contains('shared')) -and ($Branch -eq 'master' ? $_.name.Contains('N-') : $_.name.Contains("n${Branch}")) }, 'First')
          $Context.CurrentState.Installer += [ordered]@{
            Architecture         = 'arm64'
            InstallerUrl         = $Asset.browser_download_url | ConvertTo-UnescapedUri
            NestedInstallerFiles = @(
              [ordered]@{
                RelativeFilePath     = "$($Asset.name | Split-Path -LeafBase)\bin\ffmpeg.exe"
                PortableCommandAlias = 'ffmpeg'
              }
              [ordered]@{
                RelativeFilePath     = "$($Asset.name | Split-Path -LeafBase)\bin\ffplay.exe"
                PortableCommandAlias = 'ffplay'
              }
              [ordered]@{
                RelativeFilePath     = "$($Asset.name | Split-Path -LeafBase)\bin\ffprobe.exe"
                PortableCommandAlias = 'ffprobe'
              }
            )
          }

          try {
            Show-DumplingsTaskState -Context $Context
            Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions @{ WinGetIdentifier = $TargetIdentifier }
          } catch {
            Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
          }
        }
      }
    }
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
}
