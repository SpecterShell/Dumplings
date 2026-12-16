#Requires -Version 7.6
param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

if (!$Context.Preference.Dry -or !$Context.Preference.Force -or !$Context.Preference.EnableSubmit -or
  $Context.RootPath -cne $env:DUMPLINGS_ICE_REPLAY_ROOT) {
  throw 'Postman fixture hooks require the isolated Force/EnableSubmit/Dry runner.'
}

$global:PostmanIceReplay = @{
  Fixture    = Get-Content -LiteralPath (Join-Path $Context.RootPath 'requests.json') -Raw | ConvertFrom-Json -AsHashtable
  Requests   = [Collections.Generic.List[string]]::new()
  Deliveries = [Collections.Generic.List[object]]::new()
  Denied     = [Collections.Generic.List[string]]::new()
  Submit     = Get-Command -Name Submit-DumplingsIceMetadata -ErrorAction Stop
}

# Keep the replacement unbound so StatusCodeVariable targets the caller's scope,
# not the module session state that invoked this worker hook.
$rest = {
  [CmdletBinding()]
  param ([uri]$Uri, [string]$Method, [Collections.IDictionary]$Body, [string]$StatusCodeVariable)

  $replay = $global:PostmanIceReplay
  $route = "$($Body.platform):$($Body.currentVersion)"
  $caller = (Get-PSCallStack)[1].ScriptName
  $source = Split-Path -Leaf $caller
  $task = Split-Path -Leaf (Split-Path -Parent $caller)
  $request = "$task/$source $route"
  $replay.Requests.Add($request)
  if ($Uri.AbsoluteUri -cne 'https://dl.pstmn.io/update/status' -or $Method -ine 'Get' -or
    $Body.Count -ne 3 -or $Body.channel -cne 'stable' -or !$StatusCodeVariable -or
    !$replay.Fixture.Contains($route) -or $source -cnotin 'Script.ps1', 'Ice.ps1') {
    $replay.Denied.Add($request)
    throw "Unexpected offline Postman request: $Method $Uri ($request)"
  }
  $reply = $replay.Fixture[$route]
  Set-Variable -Name $StatusCodeVariable -Value $reply.Status -Scope 1
  if ($reply.Status -ne 204) { [pscustomobject]$reply.Body }
}
Set-Item -LiteralPath Function:global:Invoke-RestMethod -Value ([scriptblock]::Create($rest.ToString()))

function Set-ReplayBoundary ($OwnerCommand, $Name, [scriptblock]$Implementation) {
  $module = (Get-Command -Name $OwnerCommand -ErrorAction Stop).Module
  if (!$module.Path.StartsWith($Context.ModulePath + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
    throw "Unexpected conformance command owner: $OwnerCommand ($($module.Path))"
  }
  & $module {
    param ($Name, $Implementation)
    Set-Item -Path "Function:script:$Name" -Value $Implementation
  } $Name $Implementation
}

# Guard the shared transports, including operations that catch and log failures.
$github = {
  [CmdletBinding()]
  param ([uri]$Uri, [string]$Method = 'Get', $Body, $Token, $MaximumRetryCount)
  if ($Uri.AbsoluteUri -ceq 'https://api.github.com/user' -and $Method -ieq 'Get') { return @{ login = 'offline' } }
  $global:PostmanIceReplay.Denied.Add("GitHub $Method $Uri")
  throw "Unexpected GitHub request: $Method $Uri"
}
Set-ReplayBoundary Get-WinGetGitHubApiTokenUser Invoke-GitHubApi $github
Set-ReplayBoundary Submit-DumplingsIceMetadata Invoke-GitHubApi $github
$legacyHandlers = @{}
$existingLegacy = Get-DumplingsTaskDeliveryProvider -Kind 'Legacy'
if ($existingLegacy) { foreach ($k in $existingLegacy.Keys) { $legacyHandlers[$k] = $existingLegacy[$k] } }
$legacyHandlers['SubmitIceMetadata'] = {
  param ($Context, $Item, [Collections.IDictionary]$Values)
  # The real delivery Dry gate runs; only its input and outcome are observed.
  $proof = [ordered]@{
    PackageIdentifier = $Item.Target.PackageIdentifier; PackageVersion = $Item.Target.PackageVersion
    SourceVersion = $Item.Target.SourceVersion; PackageLocale = $Item.Target.PackageLocale
    Notes = $Values['ReleaseNotes']; Time = $Values['ReleaseTime']; Outcome = $null; Error = $null
  }
  $global:PostmanIceReplay.Deliveries.Add($proof)
  try {
    $proof.Outcome = & $global:PostmanIceReplay.Submit -Context $Context -Item $Item -Values $Values
    $proof.Outcome
  } catch {
    $proof.Error = $_.Exception.Message
    throw
  }
}
Register-DumplingsTaskDeliveryProvider -Kind 'Legacy' -Handlers $legacyHandlers
Set-ReplayBoundary Send-DumplingsTaskMessage Send-QueuedTelegramMessage {
  [CmdletBinding()]
  param ($Message, [switch]$AsMarkdown, $QueueKey, $SessionKey)
  $global:PostmanIceReplay.Denied.Add('Telegram queue')
  throw 'The Dry replay attempted to queue a Telegram message.'
}
Set-ReplayBoundary Update-WinGetManifest Invoke-WinGetInstallerDownload {
  [CmdletBinding()]
  param ([uri]$Uri, [string]$DestinationPath)
  $replay = $global:PostmanIceReplay
  if ($Uri.AbsoluteUri -cnotin @($replay.Fixture.Values | ForEach-Object { $_.Body.url } | Where-Object { $_ })) {
    $replay.Denied.Add("Installer download $Uri")
    throw "Unexpected installer download: $Uri"
  }
  [IO.File]::WriteAllText($DestinationPath, "fixture:$Uri")
  @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = '' }
}
Set-ReplayBoundary Update-WinGetManifest Get-WebResponseHeader {
  [CmdletBinding()]
  param ([uri]$Uri, [string]$Method, [int]$ConnectionTimeoutSeconds)
  $global:PostmanIceReplay.Denied.Add("Installer headers $Uri")
  throw "Unexpected installer header request: $Uri"
}
