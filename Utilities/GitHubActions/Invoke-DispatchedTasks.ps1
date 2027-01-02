#Requires -Version 7.6
# SPDX-License-Identifier: Apache-2.0
<#
.SYNOPSIS
  Safely parse GitHub Actions workflow_dispatch task parameters and invoke
  Core/Index.ps1 with separated runner parameters and preference overrides.
.DESCRIPTION
  PowerShell dictionary splatting forwards undeclared parameters into
  Core/Index.ps1's ValueFromRemainingArguments $Params array with trailing
  colons (e.g. 'EnableWrite:'), which breaks Host.Preferences overrides.
  This script parses the allowed dispatch parameter subset via the PowerShell
  AST, rejects redirections, expressions, invalid types, and out-of-repo preset
  or patch paths, and invokes Core/Index.ps1 with declared runner parameters
  splatted separately from the explicit -Params preference override array.
#>
[CmdletBinding()]
param (
  [AllowNull()][AllowEmptyString()][string]$RawParams = [string]$env:DISPATCH_PARAMS,
  [ValidateNotNullOrWhiteSpace()][string]$RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..')),
  [switch]$ResolveOnly
)

$ErrorActionPreference = 'Stop'

function Resolve-ApprovedRepoYamlPath {
  param (
    [Parameter(Mandatory)][string]$RootFull,
    [Parameter(Mandatory)][string]$Candidate,
    [Parameter(Mandatory)][string]$ParamName
  )

  if ([string]::IsNullOrWhiteSpace($Candidate)) {
    throw "Parameter '-$ParamName' requires a non-empty repository-relative YAML path."
  }
  if ([IO.Path]::IsPathRooted($Candidate) -or $Candidate -match '\A[\\/]{2}' -or $Candidate -match '(^|[\\/])\.\.($|[\\/])') {
    throw "Parameter '-$ParamName' must be a repository-relative path without '..': '$Candidate'."
  }
  $NormalizedRel = ($Candidate.Replace('\', '/') -creplace '^(?:\./)+', '')
  if ($NormalizedRel -cnotmatch '\A(?:Preset\.ya?ml|Presets/[A-Za-z0-9._-]+\.ya?ml)\z') {
    throw "Parameter '-$ParamName' only permits 'Preset.yaml' or 'Presets/<name>.yaml': '$Candidate'."
  }

  $FullPath = [IO.Path]::GetFullPath((Join-Path $RootFull $NormalizedRel))
  $RootPrefix = $RootFull.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
  if (-not $FullPath.StartsWith($RootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
    throw "Parameter '-$ParamName' escapes repository root: '$Candidate'."
  }
  if (-not (Test-Path -LiteralPath $FullPath -PathType Leaf)) {
    throw "Parameter '-$ParamName' target does not exist: '$Candidate'."
  }
  $FileInfo = Get-Item -LiteralPath $FullPath -Force -ErrorAction Stop
  if ($FileInfo.Attributes -band [IO.FileAttributes]::ReparsePoint) {
    throw "Parameter '-$ParamName' must not reference a symbolic link: '$Candidate'."
  }
  $ParentDir = $FileInfo.Directory
  while ($null -ne $ParentDir -and $ParentDir.FullName.StartsWith($RootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
    if ($ParentDir.Attributes -band [IO.FileAttributes]::ReparsePoint) {
      throw "Parameter '-$ParamName' parent directory must not be a symbolic link: '$Candidate'."
    }
    $ParentDir = $ParentDir.Parent
  }
  return $NormalizedRel
}

function ConvertFrom-DispatchAstBool {
  param (
    [Parameter(Mandatory)][Management.Automation.Language.ExpressionAst]$Expr,
    [Parameter(Mandatory)][string]$ParamName
  )
  if ($Expr -is [Management.Automation.Language.VariableExpressionAst] -and $Expr.VariablePath.UserPath -in 'true', 'false') {
    return ($Expr.VariablePath.UserPath -ieq 'true')
  }
  throw "Parameter '-$ParamName' requires a boolean literal (`$true or `$false), got: $($Expr.Extent.Text)"
}

function ConvertFrom-DispatchAstPositiveInt {
  param (
    [Parameter(Mandatory)][Management.Automation.Language.ExpressionAst]$Expr,
    [Parameter(Mandatory)][string]$ParamName,
    [int]$MinValue = 1,
    [int]$MaxValue = 65535
  )
  if ($Expr -isnot [Management.Automation.Language.ConstantExpressionAst] -or
    ($Expr.Value -isnot [int] -and $Expr.Value -isnot [long] -and $Expr.Value -isnot [uint16] -and $Expr.Value -isnot [uint32])) {
    throw "Parameter '-$ParamName' requires an integer literal, got: $($Expr.Extent.Text)"
  }
  $Val = [long]$Expr.Value
  if ($Val -lt $MinValue -or $Val -gt $MaxValue) {
    throw "Parameter '-$ParamName' must be between $MinValue and $MaxValue, got: $Val"
  }
  return [int]$Val
}

function ConvertFrom-DispatchAstString {
  param (
    [Parameter(Mandatory)][Management.Automation.Language.ExpressionAst]$Expr,
    [Parameter(Mandatory)][string]$ParamName
  )
  if ($Expr -isnot [Management.Automation.Language.ConstantExpressionAst] -or $Expr.Value -isnot [string]) {
    throw "Parameter '-$ParamName' requires a string literal, got: $($Expr.Extent.Text)"
  }
  return [string]$Expr.Value
}

function ConvertFrom-DispatchAstStringArray {
  param (
    [Parameter(Mandatory)][Management.Automation.Language.ExpressionAst]$Expr,
    [Parameter(Mandatory)][string]$ParamName
  )
  if ($Expr -is [Management.Automation.Language.ConstantExpressionAst] -and $Expr.Value -is [string]) {
    return ,[string[]]@([string]$Expr.Value)
  }
  if ($Expr -is [Management.Automation.Language.ArrayLiteralAst]) {
    $Items = [Collections.Generic.List[string]]::new()
    foreach ($Item in $Expr.Elements) {
      if ($Item -isnot [Management.Automation.Language.ConstantExpressionAst] -or $Item.Value -isnot [string]) {
        throw "Parameter '-$ParamName' array items must be string literals, got: $($Item.Extent.Text)"
      }
      $Items.Add([string]$Item.Value)
    }
    return ,[string[]]$Items.ToArray()
  }
  throw "Parameter '-$ParamName' requires a string literal or string array literal, got: $($Expr.Extent.Text)"
}

$ResolvedRoot = [IO.Path]::GetFullPath($RepoRoot)

# Canonical parameter tables separating declared Core/Index.ps1 parameters from
# Host.Preferences overrides passed via -Params.
$RunnerParamSpecs = @{
  Name            = @{ Canonical = 'Name'; Kind = 'StringArray' }
  ThrottleLimit   = @{ Canonical = 'ThrottleLimit'; Kind = 'PositiveInt'; Max = 65535 }
  PassThru        = @{ Canonical = 'PassThru'; Kind = 'Bool' }
  WorkerIsolation = @{ Canonical = 'WorkerIsolation'; Kind = 'Enum'; Allowed = @('ThreadJob', 'Process') }
  PresetPath      = @{ Canonical = 'PresetPath'; Kind = 'YamlPath' }
  PatchPath       = @{ Canonical = 'PatchPath'; Kind = 'YamlPathArray' }
}

$PreferenceParamSpecs = @{
  Force         = @{ Canonical = 'Force'; Kind = 'Bool' }
  Dry           = @{ Canonical = 'Dry'; Kind = 'Bool' }
  EnableWrite   = @{ Canonical = 'EnableWrite'; Kind = 'Bool' }
  EnableMessage = @{ Canonical = 'EnableMessage'; Kind = 'Bool' }
  EnableSubmit  = @{ Canonical = 'EnableSubmit'; Kind = 'Bool' }
  Timeout       = @{ Canonical = 'Timeout'; Kind = 'PositiveInt'; Max = 86400 }
  TargetVersion = @{ Canonical = 'TargetVersion'; Kind = 'Version' }
}

$RunnerBound = [ordered]@{
  ThrottleLimit = [uint16]4
}
$PreferenceBound = [ordered]@{
  EnableWrite   = $true
  EnableMessage = $true
  EnableSubmit  = $true
}

if (-not [string]::IsNullOrWhiteSpace($RawParams)) {
  $Tokens = $null
  $Errors = $null
  $Ast = [Management.Automation.Language.Parser]::ParseInput("Invoke-Placeholder $RawParams", [ref]$Tokens, [ref]$Errors)
  if ($Errors.Count -gt 0) {
    throw "Invalid dispatch params: $($Errors[0].Message)"
  }
  $Stmts = @($Ast.EndBlock.Statements)
  if ($Stmts.Count -ne 1 -or $Stmts[0] -isnot [Management.Automation.Language.PipelineAst] -or $Stmts[0].PipelineElements.Count -ne 1) {
    throw 'Dispatch params must contain only simple command arguments.'
  }
  $CmdAst = $Stmts[0].PipelineElements[0]
  if ($CmdAst -isnot [Management.Automation.Language.CommandAst]) {
    throw 'Dispatch params must be command arguments.'
  }
  if ($CmdAst.Redirections.Count -gt 0) {
    throw 'Dispatch params must not contain redirections.'
  }

  $Elements = @($CmdAst.CommandElements | Select-Object -Skip 1)
  $Idx = 0
  while ($Idx -lt $Elements.Count) {
    $Elem = $Elements[$Idx]
    if ($Elem -isnot [Management.Automation.Language.CommandParameterAst]) {
      throw "Unexpected positional dispatch argument: $($Elem.Extent.Text)"
    }
    $RawName = $Elem.ParameterName
    $Spec = $null
    $TargetMap = $null
    if ($RunnerParamSpecs.ContainsKey($RawName)) {
      $Spec = $RunnerParamSpecs[$RawName]
      $TargetMap = $RunnerBound
    } elseif ($PreferenceParamSpecs.ContainsKey($RawName)) {
      $Spec = $PreferenceParamSpecs[$RawName]
      $TargetMap = $PreferenceBound
    } else {
      throw "Disallowed dispatch parameter '-$RawName'."
    }
    $Canonical = $Spec.Canonical

    $ValueAst = $null
    if ($null -ne $Elem.Argument) {
      $ValueAst = $Elem.Argument
      $Idx++
    } elseif ($Idx + 1 -lt $Elements.Count -and $Elements[$Idx + 1] -isnot [Management.Automation.Language.CommandParameterAst]) {
      $ValueAst = $Elements[$Idx + 1]
      $Idx += 2
    } else {
      if ($Spec.Kind -cne 'Bool') {
        throw "Parameter '-$Canonical' requires a value."
      }
      $TargetMap[$Canonical] = $true
      $Idx++
      continue
    }

    switch ($Spec.Kind) {
      'Bool' {
        $TargetMap[$Canonical] = ConvertFrom-DispatchAstBool -Expr $ValueAst -ParamName $Canonical
      }
      'PositiveInt' {
        $IntVal = ConvertFrom-DispatchAstPositiveInt -Expr $ValueAst -ParamName $Canonical -MinValue 1 -MaxValue $Spec.Max
        $TargetMap[$Canonical] = if ($Canonical -ceq 'ThrottleLimit') { [uint16]$IntVal } else { $IntVal }
      }
      'Enum' {
        $StrVal = ConvertFrom-DispatchAstString -Expr $ValueAst -ParamName $Canonical
        $Matched = @($Spec.Allowed | Where-Object { $_ -ieq $StrVal })
        if ($Matched.Count -ne 1) {
          throw "Parameter '-$Canonical' must be one of [$($Spec.Allowed -join ', ')], got: '$StrVal'."
        }
        $TargetMap[$Canonical] = $Matched[0]
      }
      'StringArray' {
        $Arr = ConvertFrom-DispatchAstStringArray -Expr $ValueAst -ParamName $Canonical
        foreach ($Item in $Arr) {
          if ([string]::IsNullOrWhiteSpace($Item) -or $Item -match '[\p{Cc}\\/]' -or $Item -eq '.' -or $Item -eq '..') {
            throw "Parameter '-$Canonical' contains an invalid task name: '$Item'."
          }
        }
        $TargetMap[$Canonical] = [string[]]$Arr
      }
      'YamlPath' {
        $RelPath = ConvertFrom-DispatchAstString -Expr $ValueAst -ParamName $Canonical
        $TargetMap[$Canonical] = Resolve-ApprovedRepoYamlPath -RootFull $ResolvedRoot -Candidate $RelPath -ParamName $Canonical
      }
      'YamlPathArray' {
        $Arr = ConvertFrom-DispatchAstStringArray -Expr $ValueAst -ParamName $Canonical
        $ResolvedPaths = [Collections.Generic.List[string]]::new()
        foreach ($Item in $Arr) {
          $ResolvedPaths.Add((Resolve-ApprovedRepoYamlPath -RootFull $ResolvedRoot -Candidate $Item -ParamName $Canonical))
        }
        $TargetMap[$Canonical] = [string[]]$ResolvedPaths.ToArray()
      }
      'Version' {
        $StrVal = ConvertFrom-DispatchAstString -Expr $ValueAst -ParamName $Canonical
        if ($StrVal -cnotmatch '\A[0-9A-Za-z][0-9A-Za-z.+_-]*\z') {
          throw "Parameter '-$Canonical' requires a version literal, got: '$StrVal'."
        }
        $TargetMap[$Canonical] = $StrVal
      }
    }
  }
}

$PrefParams = [Collections.Generic.List[object]]::new()
foreach ($Entry in $PreferenceBound.GetEnumerator()) {
  $PrefParams.Add("-$($Entry.Key)")
  $PrefParams.Add($Entry.Value)
}

if ($ResolveOnly) {
  return [pscustomobject]@{
    RunnerBound      = $RunnerBound
    PreferenceBound  = $PreferenceBound
    Params           = $PrefParams.ToArray()
  }
}

$IndexPath = Join-Path $ResolvedRoot 'Core/Index.ps1'
& $IndexPath @RunnerBound -Params $PrefParams.ToArray()
