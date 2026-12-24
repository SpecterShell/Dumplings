param($Context)

if ($Global:DumplingsPreference['Dry'] -or -not $Global:DumplingsPreference['EnableWrite']) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Skipping GitHub branch cleanup and fast-forward because Dry is enabled or EnableWrite is disabled.'
  return
}

$UpstreamRepoOwner = $Global:DumplingsPreference['WinGetUpstreamRepoOwner'] ?? $Context.Config['WinGetUpstreamRepoOwner'] ?? 'microsoft'
$UpstreamRepoName = $Global:DumplingsPreference['WinGetUpstreamRepoName'] ?? $Context.Config['WinGetUpstreamRepoName'] ?? 'winget-pkgs'
$UpstreamRepoBranch = $Global:DumplingsPreference['WinGetUpstreamRepoBranch'] ?? $Context.Config['WinGetUpstreamRepoBranch'] ?? 'master'

if ($Global:DumplingsPreference['WinGetOriginRepoOwner']) {
  $OriginRepoOwner = $Global:DumplingsPreference.WinGetOriginRepoOwner
} elseif (Test-Path -Path 'Env:\GITHUB_ACTIONS') {
  $OriginRepoOwner = $Env:GITHUB_REPOSITORY_OWNER
} else {
  throw 'The WinGet origin repository owner is unset'
}
$OriginRepoName = $Global:DumplingsPreference['WinGetOriginRepoName'] ?? $Context.Config['WinGetOriginRepoName'] ?? 'winget-pkgs'
$OriginRepoBranch = $Global:DumplingsPreference['WinGetOriginRepoBranch'] ?? $Context.Config['WinGetOriginRepoBranch'] ?? 'master'

$ForceSyncSource = $null
$ForceSyncKey = $null
if ($Global:DumplingsPreference -is [Collections.IDictionary] -and ([Collections.IDictionary]$Global:DumplingsPreference).Contains('WinGetForceSyncUpstream')) {
  $ForceSyncSource = [Collections.IDictionary]$Global:DumplingsPreference
  $ForceSyncKey = 'WinGetForceSyncUpstream'
} elseif ($Context.Config -is [Collections.IDictionary] -and ([Collections.IDictionary]$Context.Config).Contains('ForceSyncUpstream')) {
  $ForceSyncSource = [Collections.IDictionary]$Context.Config
  $ForceSyncKey = 'ForceSyncUpstream'
}
$ForceSyncUpstream = $false
if ($null -ne $ForceSyncSource) {
  $RawForceSyncUpstream = $ForceSyncSource[$ForceSyncKey]
  if ($RawForceSyncUpstream -isnot [bool]) {
    throw 'ForceSyncUpstream must be a Boolean.'
  }
  $ForceSyncUpstream = $RawForceSyncUpstream
}

$GetObjField = {
  param($Obj, [string]$Key)
  if ($null -eq $Obj) { return $null }
  if ($Obj -is [Collections.IDictionary]) {
    if (([Collections.IDictionary]$Obj).Contains($Key)) { return ([Collections.IDictionary]$Obj)[$Key] }
    return $null
  }
  $Prop = $Obj.PSObject.Properties[$Key]
  if ($null -ne $Prop) { return $Prop.Value }
  return $null
}

$TestRateLimitOrCancel = {
  param([Exception]$Ex)
  if ($null -eq $Ex) { return $false }
  if ((Get-Command -Name 'Test-NetworkRateLimitException' -ErrorAction Ignore) -and (Test-NetworkRateLimitException -ErrorObject $Ex)) {
    return $true
  }
  $HasTimeout = $false
  for ($T = $Ex; $T; $T = $T.InnerException) {
    if ($T -is [TimeoutException]) { $HasTimeout = $true; break }
  }
  for ($Cause = $Ex; $Cause; $Cause = $Cause.InnerException) {
    if ([string]::Equals($Cause.GetType().FullName, 'Dumplings.Networking.NetworkRateLimitException', [StringComparison]::Ordinal)) {
      return $true
    }
    if (-not $HasTimeout -and $Cause -is [OperationCanceledException] -and ($Cause -isnot [Threading.Tasks.TaskCanceledException] -or $Cause.CancellationToken.IsCancellationRequested)) {
      return $true
    }
    $RespObj = & $GetObjField $Cause 'Response'
    $StatusRaw = (& $GetObjField $RespObj 'StatusCode') ?? (& $GetObjField $Cause 'StatusCode')
    if ($null -ne $StatusRaw -and [int]$StatusRaw -eq 429) {
      return $true
    }
    if ($null -ne $Cause.Data -and $Cause.Data.Contains('GitHubError') -and $null -ne $Cause.Data['GitHubError']) {
      $GhErr = $Cause.Data['GitHubError']
      if ([bool]((& $GetObjField $GhErr 'IsRateLimited') ?? $false) -or
        [bool]((& $GetObjField $GhErr 'IsPrimaryRateLimit') ?? $false) -or
        [bool]((& $GetObjField $GhErr 'IsSecondaryRateLimit') ?? $false) -or
        [int]((& $GetObjField $GhErr 'StatusCode') ?? 0) -eq 429) {
        return $true
      }
    }
    if (-not [string]::IsNullOrWhiteSpace($Cause.Message) -and
      $Cause.Message -match '(?i)secondary rate limit|API rate limit exceeded|Too Many Requests|\bHTTP\s+429\b') {
      return $true
    }
  }
  return $false
}

$GetGitHubHttpStatus = {
  param([Exception]$Ex)
  for ($Cause = $Ex; $Cause; $Cause = $Cause.InnerException) {
    if ($null -ne $Cause.Data -and $Cause.Data.Contains('GitHubError') -and $null -ne $Cause.Data['GitHubError']) {
      $GhErr = $Cause.Data['GitHubError']
      $GhStatus = & $GetObjField $GhErr 'StatusCode'
      if ($null -ne $GhStatus -and [int]$GhStatus -gt 0) { return [int]$GhStatus }
    }
    $RespObj = & $GetObjField $Cause 'Response'
    $StatusRaw = (& $GetObjField $RespObj 'StatusCode') ?? (& $GetObjField $Cause 'StatusCode')
    if ($null -ne $StatusRaw -and [int]$StatusRaw -gt 0) { return [int]$StatusRaw }
    if (-not [string]::IsNullOrWhiteSpace($Cause.Message) -and $Cause.Message -match '\bHTTP\s+(\d{3})\b') {
      return [int]$Matches[1]
    }
  }
  return 0
}

$TestFatalError = {
  param([Exception]$Ex)
  if (& $TestRateLimitOrCancel $Ex) { return $true }
  return ((& $GetGitHubHttpStatus $Ex) -eq 401)
}

$TestNonFastForward422 = {
  param([Exception]$Ex)
  if (& $TestFatalError $Ex) { return $false }
  if ((& $GetGitHubHttpStatus $Ex) -ne 422) { return $false }
  $Parts = [Collections.Generic.List[string]]::new()
  for ($Cause = $Ex; $Cause; $Cause = $Cause.InnerException) {
    if (-not [string]::IsNullOrWhiteSpace($Cause.Message)) { $Parts.Add($Cause.Message) }
    if ($null -ne $Cause.Data -and $Cause.Data.Contains('GitHubError') -and $null -ne $Cause.Data['GitHubError']) {
      $GhErr = $Cause.Data['GitHubError']
      foreach ($Field in 'Message', 'Detail', 'ResponseBody') {
        $Val = [string]((& $GetObjField $GhErr $Field) ?? '')
        if (-not [string]::IsNullOrWhiteSpace($Val)) { $Parts.Add($Val) }
      }
    }
  }
  return (($Parts -join ' ') -match '(?i)not a fast[- ]forward|cannot fast[- ]forward')
}

#region Delete merged branches
$Cursor = $null
do {
  $Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/graphql' -Method Post -Body @{
    query = @"
{
  repository(owner: "${OriginRepoOwner}", name: "${OriginRepoName}") {
    refs(
      refPrefix: "refs/heads/"
      orderBy: { field: TAG_COMMIT_DATE, direction: DESC }
      first: 100
      after: "$($Cursor ?? 'null')"
    ) {
      nodes {
        name
        associatedPullRequests(
          states: [MERGED]
          orderBy: { field: CREATED_AT, direction: DESC }
          first: 100
        ) {
          nodes {
            number
            state
            title
            url
          }
        }
      }
      pageInfo {
        endCursor
        hasNextPage
      }
    }
  }
}
"@
  }
  $Branches = $Object1.data.repository.refs.nodes.Where({ $_.associatedPullRequests.nodes.Count -gt 0 -and $_.associatedPullRequests.nodes[0].state -eq 'MERGED' })
  Write-DumplingsTaskLog -Context $Context -Message "$($Branches.Count) branch(es) in the repo ${OriginRepoOwner}/${OriginRepoName} have been merged. Deleting..."
  foreach ($Branch in $Branches) {
    try {
      Write-DumplingsTaskLog -Context $Context -Message "Deleting the branch $($Branch.name). Merged in:"
      foreach ($PullRequest in $Branch.associatedPullRequests.nodes) {
        Write-DumplingsTaskLog -Context $Context -Message "  [$($PullRequest.state)] #$($PullRequest.number) - $($PullRequest.title) - $($PullRequest.url)"
      }
      $null = Invoke-GitHubApi -Uri "https://api.github.com/repos/${OriginRepoOwner}/${OriginRepoName}/git/refs/heads/$($Branch.name)" -Method Delete
    } catch {
      if (& $TestFatalError $_.Exception) { throw }
      Write-DumplingsTaskWarning -Context $Context -Message "Failed to delete the branch $($Branch.name)" -ErrorRecord $_
    }
  }
  $Cursor = $Object1.data.repository.refs.pageInfo.endCursor
} while ($Object1.data.repository.refs.pageInfo.hasNextPage)
#endregion

#region Fast-forward
Write-DumplingsTaskLog -Context $Context -Message "Updating the branch ${OriginRepoOwner}/${OriginRepoName}/${OriginRepoBranch} to ${UpstreamRepoOwner}/${UpstreamRepoName}/${UpstreamRepoBranch}"

try {
  $SyncedViaMergeUpstream = $false
  $VerifiedNonFastForwardMerge = $false
  $OriginMeta = Invoke-GitHubApi -Uri "https://api.github.com/repos/${OriginRepoOwner}/${OriginRepoName}" -Method Get
  $OriginForkVal = & $GetObjField $OriginMeta 'fork'
  $ParentObj = & $GetObjField $OriginMeta 'parent'
  $ParentFullName = [string]((& $GetObjField $ParentObj 'full_name') ?? '')
  $ParentDefaultBranch = [string]((& $GetObjField $ParentObj 'default_branch') ?? '')
  $IsDirectUpstreamFork = ($OriginForkVal -is [bool] -and $OriginForkVal -and
    $ParentFullName -ieq "${UpstreamRepoOwner}/${UpstreamRepoName}" -and
    [string]::Equals($ParentDefaultBranch, $UpstreamRepoBranch, [StringComparison]::Ordinal))
  $CanForceReset = ($ForceSyncUpstream -and $IsDirectUpstreamFork -and
    [string]::Equals($OriginRepoBranch, $UpstreamRepoBranch, [StringComparison]::Ordinal))
  if ($IsDirectUpstreamFork) {
    try {
      $MergeResp = Invoke-GitHubApi -Uri "https://api.github.com/repos/${OriginRepoOwner}/${OriginRepoName}/merge-upstream" -Method Post -Body @{
        branch = $OriginRepoBranch
      } -MaximumRetryCount 0
      $RawBaseBranch = [string]((& $GetObjField $MergeResp 'base_branch') ?? '')
      $MergeType = [string]((& $GetObjField $MergeResp 'merge_type') ?? '')
      $ColonIdx = $RawBaseBranch.IndexOf(':')
      $MergeBaseVerified = $false
      if ($ColonIdx -gt 0 -and $ColonIdx -lt ($RawBaseBranch.Length - 1)) {
        $RespOwner = $RawBaseBranch.Substring(0, $ColonIdx)
        $RespBranch = $RawBaseBranch.Substring($ColonIdx + 1)
        if ($RespOwner -ieq $UpstreamRepoOwner -and [string]::Equals($RespBranch, $UpstreamRepoBranch, [StringComparison]::Ordinal)) {
          $MergeBaseVerified = $true
        }
      }
      if ($MergeBaseVerified -and [string]::Equals($MergeType, 'fast-forward', [StringComparison]::Ordinal)) {
        $SyncedViaMergeUpstream = $true
      } elseif ($MergeBaseVerified -and [string]::Equals($MergeType, 'merge', [StringComparison]::Ordinal)) {
        $VerifiedNonFastForwardMerge = $true
      }
    } catch {
      if (& $TestFatalError $_.Exception) { throw }
      Write-DumplingsTaskWarning -Context $Context -Message 'merge-upstream did not complete; falling back to ref synchronization' -ErrorRecord $_
    }
  }
  if (-not $SyncedViaMergeUpstream) {
    $EncodedUpstreamBranch = (($UpstreamRepoBranch -split '/') | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/'
    $EncodedOriginBranch = (($OriginRepoBranch -split '/') | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/'
    $UpstreamRef = Invoke-GitHubApi -Uri "https://api.github.com/repos/${UpstreamRepoOwner}/${UpstreamRepoName}/git/ref/heads/${EncodedUpstreamBranch}"
    $UpstreamRefName = [string]((& $GetObjField $UpstreamRef 'ref') ?? '')
    $UpstreamObj = & $GetObjField $UpstreamRef 'object'
    $UpstreamObjType = [string]((& $GetObjField $UpstreamObj 'type') ?? '')
    $UpstreamSha = [string]((& $GetObjField $UpstreamObj 'sha') ?? '')
    if (-not [string]::Equals($UpstreamRefName, "refs/heads/${UpstreamRepoBranch}", [StringComparison]::Ordinal) -or
      -not [string]::Equals($UpstreamObjType, 'commit', [StringComparison]::Ordinal) -or
      $UpstreamSha -cnotmatch '\A[0-9a-fA-F]{40}\z') {
      throw "GitHub did not return a valid commit head for '${UpstreamRepoOwner}/${UpstreamRepoName}:${UpstreamRepoBranch}'."
    }
    $OriginHead = Invoke-GitHubApi -Uri "https://api.github.com/repos/${OriginRepoOwner}/${OriginRepoName}/git/ref/heads/${EncodedOriginBranch}"
    $OriginObj = & $GetObjField $OriginHead 'object'
    $OriginSha = [string]((& $GetObjField $OriginObj 'sha') ?? '')
    if (-not [string]::Equals($OriginSha, $UpstreamSha, [StringComparison]::Ordinal)) {
      $NeedForceReset = $false
      if ($VerifiedNonFastForwardMerge -and $CanForceReset) {
        $NeedForceReset = $true
      } else {
        try {
          $null = Invoke-GitHubApi -Uri "https://api.github.com/repos/${OriginRepoOwner}/${OriginRepoName}/git/refs/heads/${EncodedOriginBranch}" -Method Patch -Body @{
            sha   = $UpstreamSha
            force = $false
          } -MaximumRetryCount 0
        } catch {
          if (& $TestFatalError $_.Exception) { throw }
          if ($CanForceReset -and (& $TestNonFastForward422 $_.Exception)) {
            Write-DumplingsTaskWarning -Context $Context -Message "Non-forced fast-forward rejected for '${OriginRepoOwner}/${OriginRepoName}:${OriginRepoBranch}'; force-resetting tracked branch to upstream '${UpstreamRepoOwner}/${UpstreamRepoName}:${UpstreamRepoBranch}' (${UpstreamSha})." -ErrorRecord $_
            $NeedForceReset = $true
          } else {
            throw
          }
        }
      }
      if ($NeedForceReset) {
        $null = Invoke-GitHubApi -Uri "https://api.github.com/repos/${OriginRepoOwner}/${OriginRepoName}/git/refs/heads/${EncodedOriginBranch}" -Method Patch -Body @{
          sha   = $UpstreamSha
          force = $true
        } -MaximumRetryCount 0
        $VerifiedHead = Invoke-GitHubApi -Uri "https://api.github.com/repos/${OriginRepoOwner}/${OriginRepoName}/git/ref/heads/${EncodedOriginBranch}"
        $VerifiedObj = & $GetObjField $VerifiedHead 'object'
        $VerifiedSha = [string]((& $GetObjField $VerifiedObj 'sha') ?? '')
        if (-not [string]::Equals($VerifiedSha, $UpstreamSha, [StringComparison]::Ordinal)) {
          throw "Forced reset read-back mismatch for '${OriginRepoOwner}/${OriginRepoName}:${OriginRepoBranch}' (expected '${UpstreamSha}', observed '${VerifiedSha}')."
        }
        Write-DumplingsTaskLog -Context $Context -Message "Force-reset '${OriginRepoOwner}/${OriginRepoName}:${OriginRepoBranch}' to upstream '${UpstreamRepoOwner}/${UpstreamRepoName}:${UpstreamRepoBranch}' (${UpstreamSha})."
      }
    }
  }
} catch {
  if (& $TestFatalError $_.Exception) { throw }
  Write-DumplingsTaskWarning -Context $Context -Message 'Failed to update the branch' -ErrorRecord $_
}
#endregion
