# SPDX-License-Identifier: MIT
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The fixture observes the runner-owned cache and shared runspace evidence.')]
param($Context)

if ($null -eq $Context -or $Context.Name -cne 'Offline.Simple') { throw 'The runner did not pass the simple context.' }
if ($Context -is [IDisposable]) { throw 'Expected a plain simple context.' }
Write-DumplingsTaskLog -Context $Context -Message 'Simple task received its context' -Level Info
$scratch = Join-Path $Global:DumplingsCache 'simple scratch.txt'
[IO.File]::WriteAllText($scratch, 'run-owned scratch')
$Global:DumplingsStorage['Conformance.Simple'] = @{
  Runspace = [runspace]::DefaultRunspace.InstanceId
  Config   = $Context.Config
  Scratch  = $scratch
}
