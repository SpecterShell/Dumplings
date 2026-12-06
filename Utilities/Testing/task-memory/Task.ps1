# SPDX-License-Identifier: MIT
param([Parameter(Mandatory)]$Context)

$fixture = Get-Content -LiteralPath (Join-Path $Global:DumplingsRoot 'fixture.json') -Raw | ConvertFrom-Json -AsHashtable
if ($fixture.Config.Count -ne 2 -or $fixture.Builds.Count -ne 3) { throw 'Invalid local task fixture.' }
if ($Context.Type -eq 'PackageTask') {
  $Context.CurrentState.Version = $fixture.Version
  $update = Get-DumplingsTaskUpdate -Context $Context
  if ($update.Outcome -cne 'Unchanged' -or $update.ShouldWrite -or $update.ShouldMessage -or $update.ShouldSubmit) {
    throw 'Expected a local unchanged comparison with no publish effects.'
  }
  Complete-DumplingsTaskUpdate -Context $Context -Update $update
  if (!$update.Completed) { throw 'Core did not complete the local package decision.' }
  return
}
$Context | Add-Member -NotePropertyName CurrentState -NotePropertyValue ([ordered]@{
    Version  = $fixture.Version
    Builds   = $fixture.Builds
    Sequence = $Context.Config.Sequence
  })
