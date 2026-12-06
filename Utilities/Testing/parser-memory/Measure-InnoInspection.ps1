#Requires -Version 7.4
<#
.SYNOPSIS
  Measure inclusive and exclusive managed allocations inside a staged Inno inspection.
.PARAMETER RunDirectory
  Frozen single-Inno fixture run from Measure-ParserMemory.ps1.
.PARAMETER OutputDirectory
  New directory for an instrumented copy of the adapter and per-pass JSONL.
.PARAMETER Function
  Native functions to instrument. Unmeasured descendants contribute to their nearest measured parent.
.PARAMETER Passes
  Number of inspections in one host. Discard initial passes when comparing warm costs.
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$RunDirectory,
  [Parameter(Mandatory)][string]$OutputDirectory,
  [string[]]$Function = @(
    'Get-InnoInfo', 'Get-InnoAnalysisContext', 'Get-InnoOffsetTable', 'Get-InnoSignatureInfo', 'Get-InnoLayout',
    'Resolve-InnoParsedLayout', 'Get-InnoPEInfo', 'Get-InnoHeaderBlockInfo', 'Read-InnoHeaderData', 'Get-InnoExtractionHeader',
    'Get-InnoPascalScriptArchitectureRequirement', 'ConvertTo-InnoPascalScriptInfo', 'Get-InnoFileEntries',
    'Get-InnoPostFileRecordInfo', 'Get-InnoRegistryAssociationInfo'
  ),
  [ValidateRange(2, 64)][int]$Passes = 12
)
$ErrorActionPreference = 'Stop'
$run = Get-Content -LiteralPath (Join-Path $RunDirectory 'run.json') -Raw | ConvertFrom-Json
if ($run.Cases.Count -ne 1 -or $run.Cases[0].Family -ne 'Inno') { throw 'Expected one pinned Inno fixture.' }
$case = $run.Cases[0]
if ((Get-FileHash -LiteralPath $case.Path).Hash -cne $case.Sha256) { throw 'Fixture hash mismatch.' }
$out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
if (Test-Path -LiteralPath $out) { throw "Output directory already exists: $out" }
$null = New-Item -Path $out -ItemType Directory
$id = 'Installer.Inno.InProcess'
Copy-Item -LiteralPath (Join-Path $RunDirectory "stage/Modules/$id") -Destination $out -Recurse
$root = Join-Path $out $id

# Instrument only executable statements, after parameter binding. try/finally
# accounts for early returns and handled failures. Never rewrite checkout code.
$seen = @{}
foreach ($file in Get-ChildItem -LiteralPath (Join-Path $root 'Libraries') -Filter '*.psm1' -Recurse) {
  $tokens = $errors = $null
  $ast = [Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors)
  if ($errors) { throw "Invalid stage source: $($file.Name)" }
  $text = $ast.Extent.Text
  $targets = $ast.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in $Function }, $false)
  foreach ($target in ($targets | Sort-Object { $_.Extent.StartOffset } -Descending)) {
    $name = $target.Name
    $statements = ($target.Body.ProcessBlock ?? $target.Body.EndBlock).Statements
    if (!$statements.Count -or $seen[$name]) { throw "Cannot instrument $name." }
    $seen[$name] = $true
    $text = $text.Insert($statements[-1].Extent.EndOffset, "`n} finally { [InnoAllocationTrace]::Leave() }`n")
    $text = $text.Insert($statements[0].Extent.StartOffset, "[InnoAllocationTrace]::Enter('$name')`ntry {`n")
  }
  if ($targets.Count) { [IO.File]::WriteAllText($file.FullName, $text) }
}
foreach ($name in $Function) { if (!$seen[$name]) { throw "Function not found: $name" } }

# One synchronous inspection at a time in a dedicated host. The process-wide
# counter includes work done by managed code on behalf of the parser.
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
public static class InnoAllocationTrace {
    public sealed class Row { public long Calls, InclusiveBytes, SelfBytes; }
    private struct Frame { public string Name; public long Start, Children; }
    private static readonly Stack<Frame> Frames = new();
    public static readonly Dictionary<string, Row> Rows = new();
    public static void Enter(string name) {
        if (!Rows.ContainsKey(name)) Rows.Add(name, new Row());
        Frames.Push(new Frame { Name = name, Start = GC.GetTotalAllocatedBytes(true) });
    }
    public static void Leave() {
        var bytes = GC.GetTotalAllocatedBytes(true);
        var frame = Frames.Pop();
        long inclusive = bytes - frame.Start;
        var row = Rows[frame.Name];
        row.Calls++;
        row.InclusiveBytes += inclusive;
        row.SelfBytes += inclusive - frame.Children;
        if (Frames.TryPop(out var parent)) { parent.Children += inclusive; Frames.Push(parent); }
    }
}
'@
$module = Import-Module -Name (Join-Path $root "$id.psd1") -PassThru
$descriptor = & $module.ExportedCommands['New-InnoFamilyPlugin']
$options = @{}
if ($case.Architecture) { $options.Architecture = $case.Architecture }
$writer = [IO.StreamWriter]::new((Join-Path $out 'inspection.jsonl'))
try {
  for ($pass = 1; $pass -le $Passes; $pass++) {
    [InnoAllocationTrace]::Rows.Clear()
    $result = & $descriptor.Operations.Inspect $case.Path $options $null
    if ($result.InstallerType -ne 'inno') { throw 'Expected Inno metadata.' }
    if ($pass -eq 1) { $result | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath (Join-Path $out 'metadata.json') }
    $result = $null
    $writer.WriteLine((@{ Pass = $pass; Rows = [InnoAllocationTrace]::Rows } | ConvertTo-Json -Depth 5 -Compress))
  }
} finally {
  $writer.Dispose()
  Remove-Module -ModuleInfo $module
}
