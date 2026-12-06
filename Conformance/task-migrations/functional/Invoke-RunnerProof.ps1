#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param([string]$Runner, [string]$Root, [int]$Workers, [string]$Preset)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-Location -LiteralPath $Root
$env:TEMP = $env:TMP = (New-Item -ItemType Directory -Path "$Root/temp").FullName
Remove-Item -LiteralPath Env:\DUMPLINGS_SECRET, Env:\GITHUB_RUN_ID -ErrorAction Ignore
function global:Install-Module { throw 'The offline runner fixture cannot install PowerShell modules.' }

function Assert-DetachedValue ($Value, [string]$Property) {
  if ($null -eq $Value -or $Value -is [ValueType] -or $Value -is [string] -or $Value -is [uri] -or $Value -is [version]) { return }
  if ($Value -is [IDisposable] -or $Value -is [scriptblock] -or $Value -is [IO.FileSystemInfo]) { throw "Result property '$Property' contains a live value." }
  if ($Value -is [Collections.IDictionary]) {
    foreach ($key in $Value.Keys) { Assert-DetachedValue $Value[$key] "$Property.$key" }
  } elseif ($Value -is [Collections.IEnumerable]) {
    foreach ($item in $Value) { Assert-DetachedValue $item "$Property[]" }
  } elseif ($Value -is [pscustomobject]) {
    foreach ($entry in $Value.PSObject.Properties) { Assert-DetachedValue $entry.Value "$Property.$($entry.Name)" }
  } else { throw "Result property '$Property' has an unexpected type: $($Value.GetType().FullName)." }
}

$caller = [runspace]::DefaultRunspace.InstanceId
$arguments = @{ Name = 'Offline.Package', 'Offline.Simple'; ThrottleLimit = $Workers; PassThru = $true }
$arguments.PresetPath = $Preset
$output = @(& $Runner @arguments 2>&1)
$errors = @($output | Where-Object { $_ -is [Management.Automation.ErrorRecord] })
if ($errors.Count) { throw "Core emitted runner errors: $($errors -join '; ')" }
if ($output.Count -ne 2) { throw "Expected two task results, got $($output.Count)." }
$storage = Get-Variable -Name DumplingsStorage -Scope Global -ValueOnly
$cache = Get-Variable -Name DumplingsCache -Scope Global -ValueOnly
$claims = $storage['__DumplingsWinGetSubmissionClaims']
if ($claims.Count) { throw 'A dry task submitted or claimed a package.' }
if ((Test-Path -LiteralPath $cache) -or (Get-ChildItem -LiteralPath "$Root/temp" -Directory -Filter 'Dumplings-*')) { throw 'Core did not clean up the run cache.' }

$results = [ordered]@{}
foreach ($result in $output | Sort-Object Name) {
  if ($result -is [IDisposable] -or $result.PSObject.Methods['Dispose']) { throw "-PassThru returned a disposable task for '$($result.Name)'." }
  if (!$result.InvocationSucceeded -or $result.InvocationSkipped) { throw "Task '$($result.Name)' did not succeed: $($result.Logs -join '; ')" }
  $properties = $result.PSObject.Properties
  foreach ($name in 'Task', 'Context', 'Owner', 'ArtifactOwner', 'ResourceOwner', 'Scope', 'InstallerFiles', 'InstallerFileEvidence', 'OwnedTrackingFiles', 'BorrowedTrackingFiles', 'OwnedFiles', 'BorrowedFiles', 'PendingTaskUpdate', 'LastQueuedTicket', 'QueueTicket') {
    if ($properties[$name] -or ($result -is [Collections.IDictionary] -and $result.Contains($name))) { throw "-PassThru exposed '$name' for '$($result.Name)'." }
  }
  foreach ($entry in $properties) { Assert-DetachedValue $entry.Value $entry.Name }
  if ($result.WrittenStatePath) { throw 'The dry task wrote state.' }

  $fixture = $storage[$result.Name.Replace('Offline.', 'Conformance.')]
  if (!$fixture -or (($caller -eq $fixture.Runspace) -ne ($Workers -eq 1))) {
    throw "Task '$($result.Name)' did not run on the expected serial/threaded path."
  }
  foreach ($name in 'Config', 'LastState', 'CurrentState', 'Status', 'Logs') {
    if ($fixture[$name] -and [object]::ReferenceEquals($result.$name, $fixture[$name])) { throw "Result '$name' aliases the invocation's live state." }
  }
  if ($result.Name -ceq 'Offline.Package' -and [object]::ReferenceEquals($result.CurrentState.Installer[0], $fixture.CurrentState.Installer[0])) {
    throw 'The detached result shares a nested installer record with its context.'
  }
  $packagePath = Join-Path $Root 'Tasks/Offline.Package'
  $json = ConvertTo-Json -InputObject $result -Depth 30 -Compress
  foreach ($path in $cache, "$packagePath/owned [fixture].exe", "$packagePath/borrowed [fixture].exe") {
    $encoded = ConvertTo-Json -InputObject ([IO.Path]::GetFullPath($path)) -Compress
    if ($json.Contains($encoded.Trim('"'), [StringComparison]::OrdinalIgnoreCase)) { throw 'A local cache or artifact path reached the detached result.' }
  }
  $results[$result.Name] = [ordered]@{
    Name = $result.Name; Type = $result.Type; InvocationSucceeded = $result.InvocationSucceeded; InvocationSkipped = $result.InvocationSkipped
    Status = [string[]]@($result.Status); Logs = [string[]]@($result.Logs)
    LastState = $result.LastState; CurrentState = $result.CurrentState
  }
}

if (Test-Path -LiteralPath $storage['Conformance.Simple'].Scratch) { throw 'Simple task scratch survived cache cleanup.' }
$packagePath = Join-Path $Root 'Tasks/Offline.Package'
if (Test-Path -LiteralPath "$packagePath/owned [fixture].exe") { throw 'The transferred artifact survived task cleanup outside the run cache.' }
if ([IO.File]::ReadAllText("$packagePath/borrowed [fixture].exe") -cne '2.0.0:borrowed') { throw 'Task cleanup removed or changed the borrowed artifact.' }

# Signature observations use the wall clock. Preserve all content except that timestamp for parity.
foreach ($signature in $results['Offline.Package'].CurrentState.InstallerSignatures.Variants.Values) {
  foreach ($record in 'Observation', 'Baseline') { if ($signature[$record]) { $null = $signature[$record].Remove('ObservedAt') } }
}
$results | ConvertTo-Json -Depth 30 -Compress | Set-Content -LiteralPath "$Root/result.json"
