# SPDX-License-Identifier: Apache-2.0
#Requires -Version 7.6

Describe 'Tasks/#FastForwardAndDeleteBranches ForceSyncUpstream' -Tag Unit, Offline {
  BeforeAll {
    $RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    $TaskScriptPath = Join-Path $RepoRoot 'Tasks/#FastForwardAndDeleteBranches/Script.ps1'
    $TaskConfigPath = Join-Path $RepoRoot 'Tasks/#FastForwardAndDeleteBranches/Config.yaml'
    $UpstreamSha = '1111111111111111111111111111111111111111'
    $OriginSha = '2222222222222222222222222222222222222222'

    function New-FakeGitHubError {
      param(
        [Parameter(Mandatory)][int]$StatusCode,
        [Parameter(Mandatory)][string]$Message,
        [string]$Detail = ''
      )
      $Ex = [InvalidOperationException]::new("GitHub API request failed: HTTP ${StatusCode} | ${Message}")
      $Ex.Data['GitHubError'] = [pscustomobject]@{
        StatusCode = $StatusCode
        Message    = $Message
        Detail     = $Detail
      }
      return $Ex
    }

    function Invoke-TaskHarness {
      param(
        [Collections.IDictionary]$Preference = @{},
        [Collections.IDictionary]$Config = @{},
        [Parameter(Mandatory)][scriptblock]$ApiHandler,
        [object[]]$MergedBranches = @()
      )

      $Logs = [Collections.Generic.List[object]]::new()
      $Calls = [Collections.Generic.List[object]]::new()
      $SavedPref = Get-Variable -Name DumplingsPreference -Scope Global -ValueOnly -ErrorAction Ignore
      $HasSavedPref = $null -ne (Get-Variable -Name DumplingsPreference -Scope Global -ErrorAction Ignore)

      $Global:DumplingsPreference = @{
        Dry                   = $false
        EnableWrite           = $true
        WinGetOriginRepoOwner = 'SpecterShell'
      }
      foreach ($Entry in $Preference.GetEnumerator()) {
        $Global:DumplingsPreference[$Entry.Key] = $Entry.Value
      }

      $Context = [pscustomobject]@{
        Name   = '#FastForwardAndDeleteBranches'
        Config = $Config
        Logs   = $Logs
      }

      $SavedGlobalFuncs = @{}
      foreach ($FnName in 'Invoke-GitHubApi', 'Write-DumplingsTaskLog', 'Write-DumplingsTaskWarning') {
        $Existing = Get-Item "Function:\global:$FnName" -ErrorAction Ignore
        if ($null -ne $Existing) { $SavedGlobalFuncs[$FnName] = $Existing.ScriptBlock }
      }
      try {
        $Global:__FastForwardTestHarness = @{
          ApiHandler     = $ApiHandler
          Calls          = $Calls
          Logs           = $Logs
          MergedBranches = @($MergedBranches)
        }

        function global:Invoke-GitHubApi {
          param($Uri, $Method = 'Get', $Body = $null, $MaximumRetryCount = 3)
          $H = $Global:__FastForwardTestHarness
          $H.Calls.Add([pscustomobject]@{
              Uri    = [string]$Uri
              Method = [string]$Method
              Body   = $Body
            })
          if ([string]$Uri -eq 'https://api.github.com/graphql') {
            return [pscustomobject]@{
              data = [pscustomobject]@{
                repository = [pscustomobject]@{
                  refs = [pscustomobject]@{
                    nodes    = @($H.MergedBranches)
                    pageInfo = [pscustomobject]@{ endCursor = $null; hasNextPage = $false }
                  }
                }
              }
            }
          }
          & $H.ApiHandler ([string]$Uri) ([string]$Method) $Body
        }
        function global:Write-DumplingsTaskLog {
          param($Context, $Message, $Level = 'Info')
          $Global:__FastForwardTestHarness.Logs.Add([pscustomobject]@{ Level = $Level; Message = [string]$Message })
        }
        function global:Write-DumplingsTaskWarning {
          param($Context, $Message, $ErrorRecord)
          $Global:__FastForwardTestHarness.Logs.Add([pscustomobject]@{ Level = 'Warning'; Message = [string]$Message; Error = $ErrorRecord })
        }

        & $TaskScriptPath -Context $Context
        return [pscustomobject]@{
          Calls = $Calls.ToArray()
          Logs  = $Logs.ToArray()
        }
      } finally {
        Remove-Variable -Name __FastForwardTestHarness -Scope Global -ErrorAction Ignore
        if ($HasSavedPref) { $Global:DumplingsPreference = $SavedPref }
        else { Remove-Variable -Name DumplingsPreference -Scope Global -ErrorAction Ignore }
        foreach ($FnName in 'Invoke-GitHubApi', 'Write-DumplingsTaskLog', 'Write-DumplingsTaskWarning') {
          if ($SavedGlobalFuncs.ContainsKey($FnName)) {
            Set-Item "Function:\global:$FnName" -Value $SavedGlobalFuncs[$FnName]
          } else {
            Remove-Item "Function:\global:$FnName" -ErrorAction Ignore
          }
        }
      }
    }

    function New-ForkRepoMeta {
      param([bool]$Fork = $true, [string]$ParentFullName = 'microsoft/winget-pkgs', [string]$ParentDefaultBranch = 'master')
      return [pscustomobject]@{
        fork   = $Fork
        parent = [pscustomobject]@{
          full_name      = $ParentFullName
          default_branch = $ParentDefaultBranch
        }
      }
    }
  }

  It 'ships ForceSyncUpstream: true in Config.yaml' {
    $Raw = Get-Content -LiteralPath $TaskConfigPath -Raw
    $Raw | Should -Match '(?m)^ForceSyncUpstream:\s*true\s*$'
  }

  It 'rejects non-Boolean ForceSyncUpstream values (string and single-element Boolean array) before making any API call and supports generic Dictionary config' {
    $ObservedCalls = [Collections.Generic.List[object]]::new()
    {
      Invoke-TaskHarness -Config @{ ForceSyncUpstream = 'false' } -ApiHandler {
        param($Uri, $Method, $Body)
        $ObservedCalls.Add("$Method $Uri")
      }
    } | Should -Throw '*ForceSyncUpstream must be a Boolean*'
    $ObservedCalls.Count | Should -Be 0

    {
      Invoke-TaskHarness -Config @{ ForceSyncUpstream = @($true) } -ApiHandler {
        param($Uri, $Method, $Body)
        $ObservedCalls.Add("$Method $Uri")
      }
    } | Should -Throw '*ForceSyncUpstream must be a Boolean*'
    $ObservedCalls.Count | Should -Be 0

    $GenericCfg = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
    $GenericCfg['ForceSyncUpstream'] = $true
    $GenRes = Invoke-TaskHarness -Config $GenericCfg -ApiHandler {
      param($Uri, $Method, $Body)
      if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs' -and $Method -eq 'Get') { return New-ForkRepoMeta }
      if ($Uri -like '*/merge-upstream') { return [pscustomobject]@{ base_branch = 'microsoft:master'; merge_type = 'fast-forward' } }
      throw "Unexpected API call: $Method $Uri"
    }
    @($GenRes.Calls | Where-Object Method -EQ 'Patch').Count | Should -Be 0
  }

  It 'allows global WinGetForceSyncUpstream = $false to override Config ForceSyncUpstream = $true' {
    $Result = Invoke-TaskHarness -Preference @{ WinGetForceSyncUpstream = $false } -Config @{ ForceSyncUpstream = $true } -ApiHandler {
      param($Uri, $Method, $Body)
      if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs' -and $Method -eq 'Get') { return New-ForkRepoMeta }
      if ($Uri -like '*/merge-upstream') { throw (New-FakeGitHubError -StatusCode 409 -Message 'Merge conflict') }
      if ($Uri -eq 'https://api.github.com/repos/microsoft/winget-pkgs/git/ref/heads/master') {
        return [pscustomobject]@{ ref = 'refs/heads/master'; object = [pscustomobject]@{ type = 'commit'; sha = $UpstreamSha } }
      }
      if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs/git/ref/heads/master') {
        return [pscustomobject]@{ ref = 'refs/heads/master'; object = [pscustomobject]@{ type = 'commit'; sha = $OriginSha } }
      }
      if ($Method -eq 'Patch' -and $Body.force -eq $false) {
        throw (New-FakeGitHubError -StatusCode 422 -Message 'Update is not a fast forward')
      }
      throw "Unexpected API call: $Method $Uri"
    }

    @($Result.Calls | Where-Object { $_.Method -eq 'Patch' -and $_.Body.force -eq $true }).Count | Should -Be 0
    @($Result.Calls | Where-Object { $_.Method -eq 'Patch' -and $_.Body.force -eq $false }).Count | Should -Be 1
  }

  It 'completes without PATCH when merge-upstream reports fast-forward with verified base_branch' {
    $Result = Invoke-TaskHarness -Config @{ ForceSyncUpstream = $true } -ApiHandler {
      param($Uri, $Method, $Body)
      if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs' -and $Method -eq 'Get') { return New-ForkRepoMeta }
      if ($Uri -like '*/merge-upstream') {
        return [pscustomobject]@{ base_branch = 'microsoft:master'; merge_type = 'fast-forward' }
      }
      throw "Unexpected API call: $Method $Uri"
    }

    @($Result.Calls | Where-Object Method -EQ 'Patch').Count | Should -Be 0
  }

  It 'force-resets tracked branch and verifies read-back after merge-upstream 409 and non-fast-forward 422' {
    $CurrentOriginSha = $OriginSha
    $Result = Invoke-TaskHarness -Config @{ ForceSyncUpstream = $true } -ApiHandler {
      param($Uri, $Method, $Body)
      if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs' -and $Method -eq 'Get') { return New-ForkRepoMeta }
      if ($Uri -like '*/merge-upstream') { throw (New-FakeGitHubError -StatusCode 409 -Message 'Merge conflict') }
      if ($Uri -eq 'https://api.github.com/repos/microsoft/winget-pkgs/git/ref/heads/master') {
        return [pscustomobject]@{ ref = 'refs/heads/master'; object = [pscustomobject]@{ type = 'commit'; sha = $UpstreamSha } }
      }
      if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs/git/ref/heads/master') {
        return [pscustomobject]@{ ref = 'refs/heads/master'; object = [pscustomobject]@{ type = 'commit'; sha = $CurrentOriginSha } }
      }
      if ($Method -eq 'Patch' -and $Body.force -eq $false) {
        throw (New-FakeGitHubError -StatusCode 422 -Message 'Update is not a fast forward')
      }
      if ($Method -eq 'Patch' -and $Body.force -eq $true) {
        $CurrentOriginSha = [string]$Body.sha
        return [pscustomobject]@{ object = [pscustomobject]@{ sha = $CurrentOriginSha } }
      }
      throw "Unexpected API call: $Method $Uri"
    }

    $ForcePatches = @($Result.Calls | Where-Object { $_.Method -eq 'Patch' -and $_.Body.force -eq $true })
    $ForcePatches.Count | Should -Be 1
    $ForcePatches[0].Body.sha | Should -BeExactly $UpstreamSha
    @($Result.Calls | Where-Object { $_.Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs/git/ref/heads/master' -and $_.Method -eq 'Get' }).Count | Should -Be 2
  }

  It 'bypasses non-forced PATCH on verified merge_type=merge and resets directly, while requiring non-forced PATCH when base_branch is unverified' {
    $VerifiedHead = $OriginSha
    $VerifiedRes = Invoke-TaskHarness -Config @{ ForceSyncUpstream = $true } -ApiHandler {
      param($Uri, $Method, $Body)
      if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs' -and $Method -eq 'Get') { return New-ForkRepoMeta }
      if ($Uri -like '*/merge-upstream') { return [pscustomobject]@{ base_branch = 'microsoft:master'; merge_type = 'merge' } }
      if ($Uri -eq 'https://api.github.com/repos/microsoft/winget-pkgs/git/ref/heads/master') {
        return [pscustomobject]@{ ref = 'refs/heads/master'; object = [pscustomobject]@{ type = 'commit'; sha = $UpstreamSha } }
      }
      if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs/git/ref/heads/master') {
        return [pscustomobject]@{ ref = 'refs/heads/master'; object = [pscustomobject]@{ type = 'commit'; sha = $VerifiedHead } }
      }
      if ($Method -eq 'Patch' -and $Body.force -eq $true) {
        $VerifiedHead = [string]$Body.sha
        return [pscustomobject]@{ object = [pscustomobject]@{ sha = $VerifiedHead } }
      }
      throw "Unexpected API call: $Method $Uri"
    }
    @($VerifiedRes.Calls | Where-Object { $_.Method -eq 'Patch' -and $_.Body.force -eq $false }).Count | Should -Be 0
    @($VerifiedRes.Calls | Where-Object { $_.Method -eq 'Patch' -and $_.Body.force -eq $true }).Count | Should -Be 1

    $MismatchRes = Invoke-TaskHarness -Config @{ ForceSyncUpstream = $true } -ApiHandler {
      param($Uri, $Method, $Body)
      if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs' -and $Method -eq 'Get') { return New-ForkRepoMeta }
      if ($Uri -like '*/merge-upstream') { return [pscustomobject]@{ base_branch = 'other-owner:master'; merge_type = 'merge' } }
      if ($Uri -eq 'https://api.github.com/repos/microsoft/winget-pkgs/git/ref/heads/master') {
        return [pscustomobject]@{ ref = 'refs/heads/master'; object = [pscustomobject]@{ type = 'commit'; sha = $UpstreamSha } }
      }
      if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs/git/ref/heads/master') {
        return [pscustomobject]@{ ref = 'refs/heads/master'; object = [pscustomobject]@{ type = 'commit'; sha = $OriginSha } }
      }
      if ($Method -eq 'Patch' -and $Body.force -eq $false) {
        return [pscustomobject]@{ object = [pscustomobject]@{ sha = $UpstreamSha } }
      }
      throw "Unexpected API call: $Method $Uri"
    }
    @($MismatchRes.Calls | Where-Object { $_.Method -eq 'Patch' -and $_.Body.force -eq $false }).Count | Should -Be 1
    @($MismatchRes.Calls | Where-Object { $_.Method -eq 'Patch' -and $_.Body.force -eq $true }).Count | Should -Be 0
  }

  It 'resets when merge_type=none but fork head differs from live upstream head' {
    $CurrentOriginSha = $OriginSha
    $Result = Invoke-TaskHarness -Config @{ ForceSyncUpstream = $true } -ApiHandler {
      param($Uri, $Method, $Body)
      if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs' -and $Method -eq 'Get') { return New-ForkRepoMeta }
      if ($Uri -like '*/merge-upstream') { return [pscustomobject]@{ base_branch = 'microsoft:master'; merge_type = 'none' } }
      if ($Uri -eq 'https://api.github.com/repos/microsoft/winget-pkgs/git/ref/heads/master') {
        return [pscustomobject]@{ ref = 'refs/heads/master'; object = [pscustomobject]@{ type = 'commit'; sha = $UpstreamSha } }
      }
      if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs/git/ref/heads/master') {
        return [pscustomobject]@{ ref = 'refs/heads/master'; object = [pscustomobject]@{ type = 'commit'; sha = $CurrentOriginSha } }
      }
      if ($Method -eq 'Patch' -and $Body.force -eq $false) {
        throw (New-FakeGitHubError -StatusCode 422 -Message 'Update is not a fast forward')
      }
      if ($Method -eq 'Patch' -and $Body.force -eq $true) {
        $CurrentOriginSha = [string]$Body.sha
        return [pscustomobject]@{ object = [pscustomobject]@{ sha = $CurrentOriginSha } }
      }
      throw "Unexpected API call: $Method $Uri"
    }

    @($Result.Calls | Where-Object { $_.Method -eq 'Patch' -and $_.Body.force -eq $true }).Count | Should -Be 1
  }

  It 'does not force-reset on an unrelated HTTP 422 or on a non-fork/mismatched branch' {
    $Unrelated422 = Invoke-TaskHarness -Config @{ ForceSyncUpstream = $true } -ApiHandler {
      param($Uri, $Method, $Body)
      if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs' -and $Method -eq 'Get') { return New-ForkRepoMeta }
      if ($Uri -like '*/merge-upstream') { throw (New-FakeGitHubError -StatusCode 409 -Message 'Merge conflict') }
      if ($Uri -eq 'https://api.github.com/repos/microsoft/winget-pkgs/git/ref/heads/master') {
        return [pscustomobject]@{ ref = 'refs/heads/master'; object = [pscustomobject]@{ type = 'commit'; sha = $UpstreamSha } }
      }
      if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs/git/ref/heads/master') {
        return [pscustomobject]@{ ref = 'refs/heads/master'; object = [pscustomobject]@{ type = 'commit'; sha = $OriginSha } }
      }
      if ($Method -eq 'Patch' -and $Body.force -eq $false) {
        throw (New-FakeGitHubError -StatusCode 422 -Message 'Repository rule violations found')
      }
      throw "Unexpected API call: $Method $Uri"
    }
    @($Unrelated422.Calls | Where-Object { $_.Method -eq 'Patch' -and $_.Body.force -eq $true }).Count | Should -Be 0

    $MismatchedBranch = Invoke-TaskHarness -Preference @{ WinGetOriginRepoBranch = 'topic-branch' } -Config @{ ForceSyncUpstream = $true } -ApiHandler {
      param($Uri, $Method, $Body)
      if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs' -and $Method -eq 'Get') { return New-ForkRepoMeta }
      if ($Uri -like '*/merge-upstream') { throw (New-FakeGitHubError -StatusCode 409 -Message 'Merge conflict') }
      if ($Uri -eq 'https://api.github.com/repos/microsoft/winget-pkgs/git/ref/heads/master') {
        return [pscustomobject]@{ ref = 'refs/heads/master'; object = [pscustomobject]@{ type = 'commit'; sha = $UpstreamSha } }
      }
      if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs/git/ref/heads/topic-branch') {
        return [pscustomobject]@{ ref = 'refs/heads/topic-branch'; object = [pscustomobject]@{ type = 'commit'; sha = $OriginSha } }
      }
      if ($Method -eq 'Patch' -and $Body.force -eq $false) {
        throw (New-FakeGitHubError -StatusCode 422 -Message 'Update is not a fast forward')
      }
      throw "Unexpected API call: $Method $Uri"
    }
    @($MismatchedBranch.Calls | Where-Object { $_.Method -eq 'Patch' -and $_.Body.force -eq $true }).Count | Should -Be 0
  }

  It 'propagates HTTP 401, rate limits, and cancellation through branch deletion and sync without forced PATCH calls, and logs read-back mismatch' {
    $Calls1 = [Collections.Generic.List[object]]::new()
    {
      Invoke-TaskHarness -Config @{ ForceSyncUpstream = $true } -ApiHandler {
        param($Uri, $Method, $Body)
        $Calls1.Add([pscustomobject]@{ Uri = $Uri; Method = $Method; Body = $Body })
        if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs' -and $Method -eq 'Get') { return New-ForkRepoMeta }
        if ($Uri -like '*/merge-upstream') { throw (New-FakeGitHubError -StatusCode 401 -Message 'Bad credentials') }
        throw "Unexpected API call: $Method $Uri"
      }
    } | Should -Throw '*401*'
    @($Calls1 | Where-Object { $_.Method -eq 'Patch' -and $_.Body.force -eq $true }).Count | Should -Be 0

    $Calls2 = [Collections.Generic.List[object]]::new()
    {
      Invoke-TaskHarness -Config @{ ForceSyncUpstream = $true } -ApiHandler {
        param($Uri, $Method, $Body)
        $Calls2.Add([pscustomobject]@{ Uri = $Uri; Method = $Method; Body = $Body })
        if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs' -and $Method -eq 'Get') { return New-ForkRepoMeta }
        if ($Uri -like '*/merge-upstream') { throw (New-FakeGitHubError -StatusCode 409 -Message 'Merge conflict') }
        if ($Uri -eq 'https://api.github.com/repos/microsoft/winget-pkgs/git/ref/heads/master') {
          return [pscustomobject]@{ ref = 'refs/heads/master'; object = [pscustomobject]@{ type = 'commit'; sha = $UpstreamSha } }
        }
        if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs/git/ref/heads/master') {
          return [pscustomobject]@{ ref = 'refs/heads/master'; object = [pscustomobject]@{ type = 'commit'; sha = $OriginSha } }
        }
        if ($Method -eq 'Patch' -and $Body.force -eq $false) { throw (New-FakeGitHubError -StatusCode 401 -Message 'Bad credentials') }
        throw "Unexpected API call: $Method $Uri"
      }
    } | Should -Throw '*401*'
    @($Calls2 | Where-Object { $_.Method -eq 'Patch' -and $_.Body.force -eq $true }).Count | Should -Be 0

    $DeleteCalls = [Collections.Generic.List[object]]::new()
    $MergedBranch = [pscustomobject]@{
      name                   = 'merged-topic'
      associatedPullRequests = [pscustomobject]@{
        nodes = @([pscustomobject]@{ number = 42; state = 'MERGED'; title = 'Test'; url = 'https://example.test/42' })
      }
    }
    {
      Invoke-TaskHarness -Config @{ ForceSyncUpstream = $true } -MergedBranches @($MergedBranch) -ApiHandler {
        param($Uri, $Method, $Body)
        $DeleteCalls.Add([pscustomobject]@{ Uri = $Uri; Method = $Method; Body = $Body })
        if ($Method -eq 'Delete') { throw (New-FakeGitHubError -StatusCode 401 -Message 'Bad credentials') }
        throw "Unexpected API call after DELETE 401: $Method $Uri"
      }
    } | Should -Throw '*401*'
    @($DeleteCalls | Where-Object { $_.Uri -like '*/merge-upstream' -or $_.Method -eq 'Patch' }).Count | Should -Be 0

    $RateCalls = [Collections.Generic.List[object]]::new()
    {
      Invoke-TaskHarness -Config @{ ForceSyncUpstream = $true } -ApiHandler {
        param($Uri, $Method, $Body)
        $RateCalls.Add([pscustomobject]@{ Uri = $Uri; Method = $Method; Body = $Body })
        if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs' -and $Method -eq 'Get') { return New-ForkRepoMeta }
        if ($Uri -like '*/merge-upstream') { throw (New-FakeGitHubError -StatusCode 429 -Message 'Too Many Requests') }
        throw "Unexpected API call: $Method $Uri"
      }
    } | Should -Throw '*429*'
    @($RateCalls | Where-Object { $_.Method -eq 'Patch' -and $_.Body.force -eq $true }).Count | Should -Be 0

    $CancelCalls = [Collections.Generic.List[object]]::new()
    {
      Invoke-TaskHarness -Config @{ ForceSyncUpstream = $true } -ApiHandler {
        param($Uri, $Method, $Body)
        $CancelCalls.Add([pscustomobject]@{ Uri = $Uri; Method = $Method; Body = $Body })
        if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs' -and $Method -eq 'Get') { return New-ForkRepoMeta }
        if ($Uri -like '*/merge-upstream') { throw [OperationCanceledException]::new('Cancelled') }
        throw "Unexpected API call: $Method $Uri"
      }
    } | Should -Throw '*Cancelled*'
    @($CancelCalls | Where-Object { $_.Method -eq 'Patch' -and $_.Body.force -eq $true }).Count | Should -Be 0

    $MismatchRes = Invoke-TaskHarness -Config @{ ForceSyncUpstream = $true } -ApiHandler {
      param($Uri, $Method, $Body)
      if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs' -and $Method -eq 'Get') { return New-ForkRepoMeta }
      if ($Uri -like '*/merge-upstream') { throw (New-FakeGitHubError -StatusCode 409 -Message 'Merge conflict') }
      if ($Uri -eq 'https://api.github.com/repos/microsoft/winget-pkgs/git/ref/heads/master') {
        return [pscustomobject]@{ ref = 'refs/heads/master'; object = [pscustomobject]@{ type = 'commit'; sha = $UpstreamSha } }
      }
      if ($Uri -eq 'https://api.github.com/repos/SpecterShell/winget-pkgs/git/ref/heads/master') {
        return [pscustomobject]@{ ref = 'refs/heads/master'; object = [pscustomobject]@{ type = 'commit'; sha = $OriginSha } }
      }
      if ($Method -eq 'Patch' -and $Body.force -eq $false) {
        throw (New-FakeGitHubError -StatusCode 422 -Message 'Update is not a fast forward')
      }
      if ($Method -eq 'Patch' -and $Body.force -eq $true) {
        return [pscustomobject]@{ object = [pscustomobject]@{ sha = $OriginSha } }
      }
      throw "Unexpected API call: $Method $Uri"
    }
    @($MismatchRes.Logs | Where-Object { $_.Level -eq 'Warning' -and $_.Error.Exception.Message -like '*Forced reset read-back mismatch*' }).Count | Should -Be 1
  }
}
