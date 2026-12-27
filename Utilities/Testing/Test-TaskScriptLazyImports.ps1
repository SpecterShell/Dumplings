# SPDX-License-Identifier: Apache-2.0
#Requires -Version 7.6
<#
.SYNOPSIS
  Validate that Dumplings task scripts explicitly import Lazy plugins before invoking their commands.
.PARAMETER Path
  Optional script paths to validate. When omitted, validates all tracked primary Tasks/*/Script.ps1 files.
.PARAMETER RepositoryRoot
  Optional repository root containing Modules/Dumplings.Plugins/Plugins.
.PARAMETER ThrowOnViolation
  Throw an exception listing all violations instead of returning violation objects.
#>
[CmdletBinding()]
param (
  [string[]]$Path,
  [string]$RepositoryRoot = ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))),
  [switch]$ThrowOnViolation
)

$ErrorActionPreference = 'Stop'

$PluginsDir = Join-Path $RepositoryRoot 'Modules\Dumplings.Plugins\Plugins'
if (-not (Test-Path -LiteralPath $PluginsDir -PathType Container)) {
  throw "Plugin catalog directory not found: '$PluginsDir'. Ensure submodules are checked out."
}

$AllPluginIds = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
$CommandToPlugin = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)

foreach ($Manifest in @(Get-ChildItem -LiteralPath $PluginsDir -Filter 'Plugin.psd1' -Recurse -File | Sort-Object FullName)) {
  $Data = Import-PowerShellDataFile -LiteralPath $Manifest.FullName
  $PluginId = [string]($Data.Id ?? $Manifest.Directory.Name)
  $null = $AllPluginIds.Add($PluginId)
  if (($Data['Activation'] ?? 'Eager') -ceq 'Lazy' -and $Data.Contains('Exports')) {
    foreach ($ExportName in @($Data['Exports'])) {
      if (-not [string]::IsNullOrWhiteSpace([string]$ExportName)) {
        $CommandToPlugin[[string]$ExportName] = $PluginId
      }
    }
  }
}

if ($AllPluginIds.Count -eq 0 -or $CommandToPlugin.Count -eq 0) {
  throw "Plugin catalog at '$PluginsDir' yielded no Lazy plugin exports ($($AllPluginIds.Count) plugins, $($CommandToPlugin.Count) Lazy commands)."
}

function Test-IsExecutableContainer {
  param ($Node)
  if ($Node -is [Management.Automation.Language.NamedBlockAst]) { return $true }
  if ($Node -is [Management.Automation.Language.StatementBlockAst]) {
    $Parent = $Node.Parent
    return (
      $Parent -is [Management.Automation.Language.IfStatementAst] -or
      $Parent -is [Management.Automation.Language.SwitchStatementAst] -or
      $Parent -is [Management.Automation.Language.TryStatementAst] -or
      $Parent -is [Management.Automation.Language.CatchClauseAst] -or
      $Parent -is [Management.Automation.Language.ForEachStatementAst] -or
      $Parent -is [Management.Automation.Language.ForStatementAst] -or
      $Parent -is [Management.Automation.Language.WhileStatementAst] -or
      $Parent -is [Management.Automation.Language.DoWhileStatementAst] -or
      $Parent -is [Management.Automation.Language.DoUntilStatementAst] -or
      $Parent -is [Management.Automation.Language.TrapStatementAst] -or
      $Parent -is [Management.Automation.Language.NamedBlockAst] -or
      $Parent -is [Management.Automation.Language.StatementBlockAst]
    )
  }
  return $false
}

function Get-StaticStringLiteral {
  param ($ExprAst, [Collections.Generic.List[string]]$Target)
  if ($null -eq $ExprAst) { return $false }
  if ($ExprAst -is [Management.Automation.Language.StringConstantExpressionAst]) {
    if ([string]::IsNullOrWhiteSpace($ExprAst.Value)) { return $false }
    $Target.Add($ExprAst.Value)
    return $true
  }
  if ($ExprAst -is [Management.Automation.Language.ArrayLiteralAst]) {
    if ($ExprAst.Elements.Count -eq 0) { return $false }
    foreach ($Elem in $ExprAst.Elements) {
      if (-not (Get-StaticStringLiteral -ExprAst $Elem -Target $Target)) { return $false }
    }
    return $true
  }
  if ($ExprAst -is [Management.Automation.Language.ParenExpressionAst]) {
    $Inner = $ExprAst.Pipeline.GetPureExpression()
    return (Get-StaticStringLiteral -ExprAst $Inner -Target $Target)
  }
  if ($ExprAst -is [Management.Automation.Language.ArrayExpressionAst]) {
    $Stmts = @($ExprAst.SubExpression.Statements)
    if ($Stmts.Count -eq 0) { return $false }
    foreach ($Stmt in $Stmts) {
      if ($Stmt -isnot [Management.Automation.Language.PipelineAst]) { return $false }
      $Inner = $Stmt.GetPureExpression()
      if (-not (Get-StaticStringLiteral -ExprAst $Inner -Target $Target)) { return $false }
    }
    return $true
  }
  return $false
}

function Get-ImportDumplingsPluginCallInfo {
  param ([Management.Automation.Language.CommandAst]$CommandAst)
  $Ids = [Collections.Generic.List[string]]::new()
  $Elems = $CommandAst.CommandElements
  $ExpectId = $false
  $SawIdArg = $false
  for ($i = 1; $i -lt $Elems.Count; $i++) {
    $El = $Elems[$i]
    if ($El -is [Management.Automation.Language.CommandParameterAst]) {
      $PName = $El.ParameterName
      if ('Id'.StartsWith($PName, [StringComparison]::OrdinalIgnoreCase)) {
        if ($SawIdArg -or $ExpectId) {
          return [pscustomobject]@{ Valid = $false; Ids = @() }
        }
        if ($null -ne $El.Argument) {
          if (-not (Get-StaticStringLiteral -ExprAst $El.Argument -Target $Ids)) {
            return [pscustomobject]@{ Valid = $false; Ids = @() }
          }
          $SawIdArg = $true
        } else {
          $ExpectId = $true
        }
      } elseif ('PassThru'.StartsWith($PName, [StringComparison]::OrdinalIgnoreCase)) {
        continue
      } else {
        return [pscustomobject]@{ Valid = $false; Ids = @() }
      }
      continue
    }
    if ($ExpectId -or -not $SawIdArg) {
      if (-not (Get-StaticStringLiteral -ExprAst $El -Target $Ids)) {
        return [pscustomobject]@{ Valid = $false; Ids = @() }
      }
      $ExpectId = $false
      $SawIdArg = $true
    } else {
      return [pscustomobject]@{ Valid = $false; Ids = @() }
    }
  }
  if ($ExpectId -or $Ids.Count -eq 0) {
    return [pscustomobject]@{ Valid = $false; Ids = @() }
  }
  return [pscustomobject]@{ Valid = $true; Ids = $Ids.ToArray() }
}

function Get-StandaloneImportedPluginId {
  param ($StatementAst)
  # Only accept an unconditional foreground standalone pipeline (reject background &, &&/||, pipes |, assignments, etc.).
  if ($StatementAst -isnot [Management.Automation.Language.PipelineAst]) { return @() }
  if ($StatementAst.Background) { return @() }
  if ($StatementAst.PipelineElements.Count -ne 1) { return @() }
  $Cmd = $StatementAst.PipelineElements[0]
  if ($Cmd -isnot [Management.Automation.Language.CommandAst]) { return @() }
  if ($Cmd.GetCommandName() -ine 'Import-DumplingsPlugin') { return @() }
  $Info = Get-ImportDumplingsPluginCallInfo -CommandAst $Cmd
  if (-not $Info.Valid) { return @() }
  return @($Info.Ids)
}

function Test-IsIndependentRunspaceBoundary {
  param ($ScriptBlockExprAst)
  if ($ScriptBlockExprAst -isnot [Management.Automation.Language.ScriptBlockExpressionAst]) { return $false }
  $OwnerCmd = $ScriptBlockExprAst.Parent
  if ($OwnerCmd -is [Management.Automation.Language.CommandParameterAst]) { $OwnerCmd = $OwnerCmd.Parent }
  if ($OwnerCmd -isnot [Management.Automation.Language.CommandAst]) { return $false }
  $CmdName = $OwnerCmd.GetCommandName()
  if ($CmdName -iin @('Start-Job', 'Start-ThreadJob')) { return $true }
  if ($CmdName -iin @('ForEach-Object', 'foreach', '%')) {
    foreach ($Elem in $OwnerCmd.CommandElements) {
      if ($Elem -is [Management.Automation.Language.CommandParameterAst] -and
        'Parallel'.StartsWith($Elem.ParameterName, [StringComparison]::OrdinalIgnoreCase)) {
        return $true
      }
    }
  }
  return $false
}

$TargetFiles = if ($PSBoundParameters.ContainsKey('Path') -and $Path.Count -gt 0) {
  @($Path | ForEach-Object { [IO.Path]::GetFullPath($_) })
} else {
  $Tracked = @(& git -c core.quotepath=false -C $RepositoryRoot ls-files -- 'Tasks/*/Script.ps1' 2>$null)
  if ($LASTEXITCODE -ne 0 -or $Tracked.Count -eq 0) {
    throw 'Failed to enumerate tracked primary Tasks/*/Script.ps1 files.'
  }
  @($Tracked | ForEach-Object { Join-Path $RepositoryRoot $_ })
}

$Violations = [Collections.Generic.List[object]]::new()

foreach ($FilePath in $TargetFiles) {
  if (-not [IO.File]::Exists($FilePath)) { continue }
  $RelLabel = if ($FilePath.StartsWith($RepositoryRoot, [StringComparison]::OrdinalIgnoreCase)) {
    $FilePath.Substring($RepositoryRoot.Length).TrimStart('\', '/').Replace('\', '/')
  } else {
    $FilePath
  }
  $Text = [IO.File]::ReadAllText($FilePath)
  $Tokens = $null
  $Errors = $null
  $Ast = [Management.Automation.Language.Parser]::ParseInput($Text, $RelLabel, [ref]$Tokens, [ref]$Errors)
  if ($Errors -and $Errors.Count -gt 0) {
    $Violations.Add([pscustomobject]@{
        Path    = $RelLabel
        Line    = $Errors[0].Extent.StartLineNumber
        Kind    = 'ParseError'
        Message = $Errors[0].Message
      })
    continue
  }

  $AllCommands = @($Ast.FindAll({ param($N) $N -is [Management.Automation.Language.CommandAst] }, $true))

  # 1. Validate every Import-DumplingsPlugin invocation in the script uses static known ordinal plugin IDs.
  foreach ($Cmd in $AllCommands) {
    if ($Cmd.GetCommandName() -ine 'Import-DumplingsPlugin') { continue }
    $Info = Get-ImportDumplingsPluginCallInfo -CommandAst $Cmd
    if (-not $Info.Valid) {
      $Violations.Add([pscustomobject]@{
          Path    = $RelLabel
          Line    = $Cmd.Extent.StartLineNumber
          Kind    = 'DynamicImport'
          Message = "Import-DumplingsPlugin in task scripts must use static string literal plugin IDs: $($Cmd.Extent.Text)"
        })
      continue
    }
    foreach ($DeclaredId in $Info.Ids) {
      if (-not $AllPluginIds.Contains($DeclaredId)) {
        $Violations.Add([pscustomobject]@{
            Path    = $RelLabel
            Line    = $Cmd.Extent.StartLineNumber
            Kind    = 'UnknownPluginId'
            Message = "Import-DumplingsPlugin references unknown or mis-cased plugin ID '$DeclaredId'."
          })
      }
    }
  }

  # 2. Verify every Lazy command call site is dominated by a prior unconditional Import-DumplingsPlugin '<Owner>'.
  foreach ($Cmd in $AllCommands) {
    $CmdName = $Cmd.GetCommandName()
    if ([string]::IsNullOrWhiteSpace($CmdName)) { continue }
    $OwnerPlugin = $null
    if (-not $CommandToPlugin.TryGetValue($CmdName, [ref]$OwnerPlugin)) { continue }

    $Satisfied = $false
    $Cursor = $Cmd
    while ($null -ne $Cursor -and -not $Satisfied) {
      $Parent = $Cursor.Parent
      if ($null -eq $Parent) { break }
      if (Test-IsExecutableContainer -Node $Parent) {
        $Stmts = @($Parent.Statements)
        $ChildIndex = -1
        for ($idx = 0; $idx -lt $Stmts.Count; $idx++) {
          if ([object]::ReferenceEquals($Stmts[$idx], $Cursor)) {
            $ChildIndex = $idx
            break
          }
        }
        if ($ChildIndex -gt 0) {
          for ($prev = 0; $prev -lt $ChildIndex; $prev++) {
            foreach ($ImportedId in (Get-StandaloneImportedPluginId -StatementAst $Stmts[$prev])) {
              if ($ImportedId -ceq $OwnerPlugin) {
                $Satisfied = $true
                break
              }
            }
            if ($Satisfied) { break }
          }
        }
      }
      if (Test-IsIndependentRunspaceBoundary -ScriptBlockExprAst $Parent) { break }
      $Cursor = $Parent
    }

    if (-not $Satisfied) {
      $Violations.Add([pscustomobject]@{
          Path    = $RelLabel
          Line    = $Cmd.Extent.StartLineNumber
          Kind    = 'MissingLazyImport'
          Message = "Command '$CmdName' belongs to Lazy plugin '$OwnerPlugin' and requires a prior unconditional Import-DumplingsPlugin '$OwnerPlugin'."
        })
    }
  }
}

if ($ThrowOnViolation -and $Violations.Count -gt 0) {
  $Summary = ($Violations | ForEach-Object { "$($_.Path):$($_.Line) [$($_.Kind)] $($_.Message)" }) -join [Environment]::NewLine
  throw "Task script lazy-import guard failed with $($Violations.Count) violation(s):`n$Summary"
}

return $Violations.ToArray()
