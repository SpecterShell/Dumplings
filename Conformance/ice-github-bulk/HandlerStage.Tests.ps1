#Requires -Version 7.6
# SPDX-License-Identifier: MIT

Describe 'Staged GitHub release body handler' -Tag Offline -Skip:(-not $IsWindows) {
  It 'resolves the bundled handler, refuses mismatches, and uses the saved tag if no ID was supplied' {
    $root = [IO.Path]::GetFullPath("$PSScriptRoot/../..")
    $stage = & "$root/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$TestDrive/stage" -Plugin Task.Package
    $out = & "$PSHOME/pwsh.exe" -NoProfile -NonInteractive -Command {
      param($Path)
      $ErrorActionPreference = 'Stop'
      Import-Module PowerHTML -ErrorAction Stop
      $null = & "$Path/Import-Plugins.ps1"
      if (Get-Module PackageModule) { throw 'Imported the checkout instead of the stage.' }

      $Global:OfflineReply = [pscustomobject]@{
        tag_name = 'v1.2.3'; body = 'Release **notes**.'; id = 42; url = 'https://api.github.com/repos/example/project/releases/42'
      }
      $Global:OfflineCalls = [Collections.Generic.List[string]]::new()
      & (Get-Module TaskIce) {
        function script:Invoke-GitHubApi {
          param([uri]$Uri)
          $Global:OfflineCalls.Add($Uri.AbsoluteUri)
          if ($Uri.AbsoluteUri -cnotin @('https://api.github.com/repos/example/project/releases/tags/v1.2.3', 'https://api.github.com/repos/example/project/releases/42')) {
            throw 'Unexpected HTTP request in stage test.'
          }
          return $Global:OfflineReply
        }
      }

      $config = @{ StateFormat = 2; WinGetIdentifier = 'Example.Project'; WinGetOriginRepoOwner = 'offline'; Ice = @{
          Handler = 'GitHubReleaseBody'; Repository = 'example/project'; Locale = 'en-US'; Fields = @('ReleaseNotes'); RetryRuns = 3
        } 
      }
      $context = [pscustomobject]@{ Config = $config; Services = @{ publish = @() }; CurrentState = @{ Version = '1.2.3'; Locale = @() }; IceSnapshot = $null }
      $response = [pscustomobject]@{ tag_name = 'v1.2.3'; body = $null }
      Register-DumplingsTaskIce -Context $context -GitHubRelease $response -CurrentState $context.CurrentState
      if ($context.IceSnapshot.Lookup.Contains('ReleaseId') -or $Global:OfflineCalls.Count) { throw 'Discovery unexpectedly used the transport.' }

      $handler = {
        param ($Task)
        Invoke-TaskIceLookup -Context $Task -Target $Task.IceSnapshot.Target -Lookup $Task.IceSnapshot.Lookup -Fields 'ReleaseNotes'
      }
      $module = Get-Module TaskIce
      $result = & $module $handler $context
      if ($result.ReleaseNotes -cne 'Release notes.' -or $Global:OfflineCalls[-1] -cnotlike '*/tags/v1.2.3') { throw 'Exact tag did not deliver.' }
      $context.IceSnapshot.Lookup.ReleaseId = '42'
      $Global:OfflineReply.id = 43
      $result = & $module $handler $context
      if ($result.Count -or $Global:OfflineCalls[-1] -cnotlike '*/42') { throw 'Wrong release ID was accepted.' }
      $config.Ice.Repository = 'example/other'
      $result = & $module $handler $context
      if ($result.Count -or $Global:OfflineCalls.Count -ne 2) { throw 'Changed repository reached transport.' }

      $config.Ice.Repository = 'example/project'
      $config.Ice.TagPrefix = 'release.+'
      $response = [pscustomobject]@{ id = 42; tag_name = 'release.+1.2.3'; body = $null }
      Register-DumplingsTaskIce -Context $context -GitHubRelease $response -CurrentState $context.CurrentState
      $Global:OfflineReply.tag_name = $response.tag_name
      $Global:OfflineReply.id = $response.id
      $result = & $module $handler $context
      if ($result.ReleaseNotes -cne 'Release notes.' -or $Global:OfflineCalls.Count -ne 3 -or
        $Global:OfflineCalls[-1] -cnotlike '*/42') { throw 'Literal prefix did not deliver by saved ID.' }

      foreach ($tag in 'releaseXX1.2.3', 'Release.+1.2.3', 'release.+1.2.30', 'v1.2.3') {
        $context.IceSnapshot.Lookup.Tag = $tag
        $result = & $module $handler $context
        if ($result.Count -or $Global:OfflineCalls.Count -ne 3) { throw "Invalid prefixed tag reached transport: $tag" }
      }
      $context.IceSnapshot.Lookup.Tag = $response.tag_name
      $context.IceSnapshot.Lookup.Remove('ReleaseId')
      $result = & $module $handler $context
      if ($result.Count -or $Global:OfflineCalls.Count -ne 3) { throw 'Prefixed lookup without a saved ID reached transport.' }
      'verified staged GitHub Ice handler'
    } -args $stage.FullName 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($out -join "`n")
    $out | Should -Contain 'verified staged GitHub Ice handler'
  }
}
