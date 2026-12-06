# SPDX-License-Identifier: MIT

# The frozen before-side scripts still use the old receiver. Load the models
# here, not through the normal task loader, which deliberately omits them.
$packageModuleRoot = Join-Path $PSScriptRoot '../../Modules/Dumplings.Plugins'
. "$packageModuleRoot/Tests/Support/LegacyTaskModels/Import.ps1"

function New-ReplayPackageContext {
  [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Constructs a test context from an existing fixture.')]
  param ([string]$Name, [string]$Path, [Collections.IDictionary]$Config, [switch]$Legacy)

  $properties = @{ Name = $Name; Path = $Path; Config = (Copy-Object $Config) }
  if ($Legacy) { return [PackageTask]::new($properties) }
  New-DumplingsPackageTaskContext -Properties $properties
}

function Invoke-ReplayPackageScript {
  [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidAssignmentToAutomaticVariable', '', Justification = 'Frozen scripts expect the original dynamically scoped receiver.')]
  param ($Task, $Script = $Task.ScriptPath, [switch]$Legacy)

  if ($Legacy) {
    $this = $Task
    & $Script
    return
  }
  $ast = if ($Script -is [scriptblock]) { $Script.Ast } else {
    [Management.Automation.Language.Parser]::ParseFile($Script, [ref]$null, [ref]$null)
  }
  if ('Context' -notin $ast.ParamBlock.Parameters.Name.VariablePath.UserPath) {
    throw "Candidate for '$($Task.Name)' must declare an explicit Context parameter."
  }
  & $Script -Context $Task
}

function Close-ReplayPackageContext ($Task) {
  if ($Task -is [IDisposable]) { $Task.Dispose() }
  else { $Task.ArtifactOwner.Dispose() }
}
