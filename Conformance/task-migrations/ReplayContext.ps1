# SPDX-License-Identifier: MIT

# The frozen before-side scripts still use the old receiver. Load the models
# here, not through the normal task loader, which deliberately omits them.
$packageModuleRoot = Join-Path $PSScriptRoot '../../Modules/Dumplings.Plugins'
. "$packageModuleRoot/Tests/Support/LegacyTaskModels/Import.ps1"

function New-ReplayPackageContext {
  [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Constructs a test context from an existing fixture.')]
  param (
    [string]$Name,
    [string]$Path,
    [Collections.IDictionary]$Config,
    [string]$ReferenceRepoPath,
    [switch]$Legacy
  )

  $resolvedRepo = if (-not [string]::IsNullOrWhiteSpace($ReferenceRepoPath)) {
    $ReferenceRepoPath
  } elseif ($Global:DumplingsPreference -is [Collections.IDictionary] -and $Global:DumplingsPreference['LocalRepoPath']) {
    [string]$Global:DumplingsPreference['LocalRepoPath']
  } else {
    $defaultRef = Join-Path $PSScriptRoot 'reference'
    if (Test-Path -LiteralPath (Join-Path $defaultRef 'manifests') -PathType Container) { $defaultRef } else { $null }
  }
  $properties = @{ Name = $Name; Path = $Path; Config = (Copy-Object $Config) }
  if (-not [string]::IsNullOrWhiteSpace($resolvedRepo) -and (Test-Path -LiteralPath (Join-Path $resolvedRepo 'manifests') -PathType Container)) {
    $pub = & "$PSScriptRoot/New-OfflineLocalPublication.ps1" -RepoPath $resolvedRepo
    $properties['Services'] = @{ publish = @($pub) }
  }
  if ($Legacy) {
    $task = [PackageTask]::new($properties)
    if ($properties.ContainsKey('Services')) {
      $task | Add-Member -NotePropertyName Services -NotePropertyValue $properties['Services'] -Force
    }
    return $task
  }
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

function Get-ReplayPersistedState {
  param (
    [Parameter(Mandatory)][string]$WorkDir,
    [switch]$Legacy
  )

  $numericLogs = @(Get-ChildItem -LiteralPath $WorkDir -Filter 'Log_*.yaml' -File -ErrorAction Ignore |
      Where-Object { $_.BaseName -match '^Log_\d+$' } |
      Sort-Object { [long]($_.BaseName.Substring(4)) })
  if ($numericLogs.Count -gt 0) {
    $snap = Get-Content -LiteralPath $numericLogs[-1].FullName -Raw | ConvertFrom-Yaml -Ordered
    if ($snap -is [Collections.IDictionary] -and ([Collections.IDictionary]$snap).Contains('State')) {
      return $snap['State']
    }
    return $snap
  }
  if ($Legacy) {
    $statePath = Join-Path $WorkDir 'State.yaml'
    if (Test-Path -LiteralPath $statePath -PathType Leaf) {
      return (Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Yaml -Ordered)
    }
  }
  return $null
}
