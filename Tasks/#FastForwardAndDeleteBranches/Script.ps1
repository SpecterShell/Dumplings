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
      if (& $TestRateLimitOrCancel $_.Exception) { throw }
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
  $OriginMeta = Invoke-GitHubApi -Uri "https://api.github.com/repos/${OriginRepoOwner}/${OriginRepoName}" -Method Get
  $OriginForkVal = & $GetObjField $OriginMeta 'fork'
  $ParentObj = & $GetObjField $OriginMeta 'parent'
  $ParentFullName = [string]((& $GetObjField $ParentObj 'full_name') ?? '')
  $ParentDefaultBranch = [string]((& $GetObjField $ParentObj 'default_branch') ?? '')
  $IsDirectUpstreamFork = ($OriginForkVal -is [bool] -and $OriginForkVal -and
    $ParentFullName -ieq "${UpstreamRepoOwner}/${UpstreamRepoName}" -and
    [string]::Equals($ParentDefaultBranch, $UpstreamRepoBranch, [StringComparison]::Ordinal))
  if ($IsDirectUpstreamFork) {
    try {
      $MergeResp = Invoke-GitHubApi -Uri "https://api.github.com/repos/${OriginRepoOwner}/${OriginRepoName}/merge-upstream" -Method Post -Body @{
        branch = $OriginRepoBranch
      } -MaximumRetryCount 0
      $RawBaseBranch = [string]((& $GetObjField $MergeResp 'base_branch') ?? '')
      $ColonIdx = $RawBaseBranch.IndexOf(':')
      if ($ColonIdx -gt 0 -and $ColonIdx -lt ($RawBaseBranch.Length - 1)) {
        $RespOwner = $RawBaseBranch.Substring(0, $ColonIdx)
        $RespBranch = $RawBaseBranch.Substring($ColonIdx + 1)
        if ($RespOwner -ieq $UpstreamRepoOwner -and [string]::Equals($RespBranch, $UpstreamRepoBranch, [StringComparison]::Ordinal)) {
          $SyncedViaMergeUpstream = $true
        }
      }
    } catch {
      if (& $TestRateLimitOrCancel $_.Exception) { throw }
      Write-DumplingsTaskWarning -Context $Context -Message 'merge-upstream did not complete; falling back to non-forced ref fast-forward' -ErrorRecord $_
    }
  }
  if (-not $SyncedViaMergeUpstream) {
    $EncodedUpstreamBranch = (($UpstreamRepoBranch -split '/') | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/'
    $EncodedOriginBranch = (($OriginRepoBranch -split '/') | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/'
    $UpstreamSha = (Invoke-GitHubApi -Uri "https://api.github.com/repos/${UpstreamRepoOwner}/${UpstreamRepoName}/git/ref/heads/${EncodedUpstreamBranch}").object.sha
    $OriginHead = Invoke-GitHubApi -Uri "https://api.github.com/repos/${OriginRepoOwner}/${OriginRepoName}/git/ref/heads/${EncodedOriginBranch}"
    if (-not [string]::Equals([string]$OriginHead.object.sha, [string]$UpstreamSha, [StringComparison]::Ordinal)) {
      $null = Invoke-GitHubApi -Uri "https://api.github.com/repos/${OriginRepoOwner}/${OriginRepoName}/git/refs/heads/${EncodedOriginBranch}" -Method Patch -Body @{
        sha   = $UpstreamSha
        force = $false
      } -MaximumRetryCount 0
    }
  }
} catch {
  if (& $TestRateLimitOrCancel $_.Exception) { throw }
  Write-DumplingsTaskWarning -Context $Context -Message 'Failed to update the branch' -ErrorRecord $_
}
#endregion
