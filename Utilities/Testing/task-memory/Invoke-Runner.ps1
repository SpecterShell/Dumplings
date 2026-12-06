#Requires -Version 7.4
# SPDX-License-Identifier: MIT
param([Parameter(Mandatory)][string]$Project)

$ErrorActionPreference = 'Stop'
$env:CI = '1'
$env:DUMPLINGS_TEST_OFFLINE = '1'
$ProgressPreference = 'SilentlyContinue'
Set-Location -LiteralPath $Project
if ((Test-Path -LiteralPath './Outputs') -or (Test-Path -LiteralPath './.env') -or (Test-Path -LiteralPath './Secret.yaml')) {
  throw 'Use only a fresh soak project with no outputs or secrets.'
}
if ([IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetTempPath()) -ne (Join-Path $Project 'tmp')) {
  throw 'The child process must use a temp directory inside the soak project.'
}
function global:Install-Module { throw 'The offline soak does not install PowerShell modules.' }
if (!(Get-Module -Name powershell-yaml -ListAvailable)) { throw 'Install powershell-yaml before running the offline soak.' }
$settings = Get-Content -LiteralPath ./settings.json -Raw | ConvertFrom-Json
Add-Type -LiteralPath (Join-Path $Project 'Probe.cs')
[Dumplings.TaskMemory.Probe]::Initialize($Project, $settings.Tasks, $settings.Workers, $settings.SampleEvery, $settings.PayloadBytes, $settings.Diagnostic)
$arguments = @{ Path = './Tasks'; ThrottleLimit = $settings.Workers; PresetPath = './Runner.yaml' }
& ./Core/Index.ps1 @arguments
[Dumplings.TaskMemory.Probe]::Record('after-run')
[Dumplings.TaskMemory.Probe]::Validate()
if (Get-Job -Name 'DumplingsWok*') { throw 'Core left thread jobs registered.' }
if (Test-Path -LiteralPath $Global:DumplingsCache) { throw 'Core cache was not cleaned up.' }
if ($settings.CollectAfterRun) {
  [GC]::Collect(2, [GCCollectionMode]::Forced, $true, $true)
  [GC]::WaitForPendingFinalizers()
  [GC]::Collect(2, [GCCollectionMode]::Forced, $true, $true)
  [Dumplings.TaskMemory.Probe]::Record('post-gc')
}
