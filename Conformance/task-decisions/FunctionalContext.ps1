# SPDX-License-Identifier: MIT

function New-DecisionTestContext {
  [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Allocates only a temporary conformance fixture.')]
  param ([string]$Path, [Collections.IDictionary]$Config = @{})

  $null = New-Item -ItemType Directory -Path $Path -Force
  Set-Content -LiteralPath (Join-Path $Path 'Script.ps1') -Value 'param($Context)'
  $context = New-DumplingsPackageTaskContext -Properties @{ Name = 'Offline'; Path = $Path; Config = $Config }
  $context | Add-Member -NotePropertyMembers @{ Effects = [Collections.Generic.List[string]]::new(); PrintedReleaseTime = $null }
  $context
}
