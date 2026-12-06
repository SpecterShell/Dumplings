# SPDX-License-Identifier: MIT
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The fixture shares reference evidence across runner runspaces.')]
param($Context)

if ($null -eq $Context -or $Context.Name -cne 'Offline.Package') { throw 'The runner did not pass the package context.' }
$ErrorActionPreference = 'Stop'
if ($Context -is [IDisposable] -or $Context.ArtifactOwner -isnot [IDisposable]) { throw 'Expected a plain package context with a separate disposable artifact owner.' }
$Candidate = [ordered]@{
  Installer = @(
    [ordered]@{ Architecture = 'x64'; InstallerUrl = 'https://example.invalid/owned.exe' }
    [ordered]@{ Architecture = 'arm64'; InstallerUrl = 'https://example.invalid/borrowed.exe' }
  )
  Locale    = @()
}
$Fixture = @{
  '/owned.exe'    = @{ Path = Join-Path $Context.Path 'owned [fixture].exe'; OwnsFile = $true }
  '/borrowed.exe' = @{ Path = Join-Path $Context.Path 'borrowed [fixture].exe'; OwnsFile = $false }
}
$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Candidate -InstallerTracking @{
  Validator = 'Hash'; RequestKey = 'functional-runner-offline-fixture'
  Download    = { param($Uri) $Fixture[$Uri.AbsolutePath] }.GetNewClosure()
  ReadVersion = { param($Path) [IO.File]::ReadAllText($Path).Split(':')[0] }
}
if (!$Update.Accepted -or !$Update.ShouldWrite -or !$Update.ShouldMessage -or !$Update.ShouldSubmit) {
  throw 'Expected a release update that exercises all three runner permission gates.'
}
$Update.CandidateState.Locale += [ordered]@{ Locale = 'en-US'; Key = 'ReleaseNotes'; Value = 'Offline notes' }
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
if (!$Update.Completed) { throw 'The package update did not complete.' }
$Context.LastQueuedTicket = [pscustomobject]@{ State = 'Queued'; Id = 'offline-ticket-canary' }
foreach ($artifact in $Fixture.Values) {
  if (-not (Test-Path -LiteralPath $artifact.Path -PathType Leaf)) { throw "An artifact was released before task completion: $($artifact.Path)" }
}
$Global:DumplingsStorage['Conformance.Package'] = @{
  Runspace     = [runspace]::DefaultRunspace.InstanceId
  Config       = $Context.Config
  CurrentState = $Context.CurrentState
  LastState    = $Context.LastState
  Status       = $Context.Status
  Logs         = $Context.Logs
}
