#Requires -Version 7.4
using namespace System.Management.Automation.Language

<#
.SYNOPSIS
  Stage standard terminal PackageTask switches for offline comparison without changing Tasks.
.PARAMETER RunDirectory
  New evidence directory. Each batch contains before/after trees with the same task-relative paths.
.PARAMETER BatchSize
  Maximum scripts per comparison batch.
.PARAMETER TaskRoot
  Tasks from the checkout to use as the before image. Defaults to the live repository.
#>
param([Parameter(Mandatory)][string]$RunDirectory, [ValidateRange(1, 1000)][int]$BatchSize = 450, [string]$TaskRoot)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$tasks = if ($TaskRoot) { (Resolve-Path -LiteralPath $TaskRoot).ProviderPath } else { Join-Path $root Tasks }
$run = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($RunDirectory)
if (Test-Path -LiteralPath $run) { throw "Choose a new run directory: $run" }
$null = [IO.Directory]::CreateDirectory($run)
$inventory = [Collections.Generic.List[object]]::new()
$utf8 = [Text.UTF8Encoding]::new($false, $true)
$accepted = 0

function Convert-StandardSwitch([string]$Text) {
  $tokens = $errors = $null
  $ast = [Parser]::ParseInput($Text, [ref]$tokens, [ref]$errors)
  if ($errors) { return @{ Reason = 'source parse error' } }
  $switch = $ast.EndBlock.Statements | Select-Object -Last 1
  if ($switch -isnot [SwitchStatementAst] -or $switch.Flags -ne [SwitchFlags]::Regex -or $switch.Label -or $switch.Condition.Extent.Text -ine '$this.Check()') { return @{ Reason = 'not a single terminal regex check' } }
  $clauses = $switch.Clauses
  if ($switch.Default -or $clauses.Count -ne 3 -or ($clauses.Item1.Value -join ';') -cne 'New|Changed|Updated;Changed|Updated;Updated') { return @{ Reason = 'custom status branches' } }
  $first = $clauses[0].Item2.Statements
  if ($first.Count -lt 2 -or $first[-2].Extent.Text -ine '$this.Print()' -or $first[-1].Extent.Text -ine '$this.Write()' -or
    $clauses[1].Item2.Statements.Count -ne 1 -or $clauses[1].Item2.Statements[0].Extent.Text -ine '$this.Message()' -or
    $clauses[2].Item2.Statements.Count -ne 1 -or $clauses[2].Item2.Statements[0].Extent.Text -ine '$this.Submit()') { return @{ Reason = 'custom effects' } }
  $start = $switch.Extent.StartOffset
  $end = $switch.Extent.EndOffset
  $prefix = $Text.Substring(0, $start)
  $bodyStart = $clauses[0].Item2.Extent.StartOffset + 1
  $bodyEnd = $first[-2].Extent.StartOffset
  $body = $Text.Substring($bodyStart, $bodyEnd - $bodyStart)
  $statusPattern = '\$this\.Status\.Contains\([''"]New[''"]\)'
  if ($Text -match '\$(?:\{)?TaskUpdate\b' -or
    ($Text -replace $statusPattern, '') -match '\$this\.(?:Status|MessageEnabled|Logs|PendingTaskUpdate)\b' -or
    $prefix -match '(?i)\$this\.(?:Check|CheckInstallerUpdates|Print|Write|Message|Submit)\s*\(' -or
    $body -match '(?i)\$this\.(?:Check|Print|Write|Submit|Message|Dispose|ResetMessage|CheckInstallerUpdates)\s*\(') { return @{ Reason = 'depends on intermediate task status or effects' } }
  # A separately compiled helper may change the checked identity or depend on the switch's dynamic scope.
  $helpers = @($ast.FindAll({ param($n) $n -is [FunctionDefinitionAst] }, $true) | ForEach-Object Name)
  $nodes = $clauses[0].Item2.FindAll({ param($n)
      $n -is [BreakStatementAst] -or $n -is [ContinueStatementAst] -or $n -is [ReturnStatementAst] -or $n -is [ExitStatementAst] -or
      $n -is [VariableExpressionAst] -or $n -is [CommandAst] -or $n -is [AssignmentStatementAst]
    }, $true)
  foreach ($node in $nodes) {
    if ($node -is [CommandAst]) {
      if ($node.GetCommandName() -in $helpers -or $node.InvocationOperator -in [TokenKind]::Dot, [TokenKind]::Ampersand) { return @{ Reason = 'enrichment invokes a local or dynamic helper' } }
    } elseif ($node -is [AssignmentStatementAst]) {
      if ($node.Left.Extent.Text -match '(?i)(?:\.|\[\s*[''"])(?:InstallerUrl|Version|CurrentState|Installer)(?:[''"]\s*\])?\s*$') { return @{ Reason = 'enrichment replaces checked identity' } }
    } elseif ($node -is [VariableExpressionAst]) {
      if ($node.VariablePath.UserPath -eq 'switch') { return @{ Reason = 'uses switch-dependent variables' } }
      if ($node.VariablePath.UserPath -eq 'Matches') {
        # A successful scalar match in an enclosing if clause binds $Matches independently of the outer switch.
        $bound = $false
        for ($p = $node.Parent; $p -and $p -ne $switch; $p = $p.Parent) {
          if ($p -isnot [IfStatementAst]) { continue }
          foreach ($clause in $p.Clauses) {
            $test = $clause.Item1.PipelineElements
            if ($node.Extent.StartOffset -le $clause.Item2.Extent.StartOffset -or $node.Extent.EndOffset -ge $clause.Item2.Extent.EndOffset -or $test.Count -ne 1) { continue }
            $condition = $test[0].Expression
            # A successful AND requires its right operand to have actually run.
            while ($condition.Operator -eq [TokenKind]::And) { $condition = $condition.Right }
            if ($condition.Operator -in [TokenKind]::Imatch, [TokenKind]::Cmatch -and
              $condition.Left.Extent.Text -match '(?i)(\.Name|\.InnerText|\.Content|\.Trim\(\)|^\$String|^\$Line|^\$Lines\[\$Index\])$|^\[string\]') { $bound = $true; break }
          }
          if ($bound) { break }
        }
        if (-not $bound) { return @{ Reason = 'uses switch-dependent variables' } }
      }
      if ($node.VariablePath.UserPath -notin '_', 'PSItem') { continue }
      # Pipelines and catch blocks bind their own $_. A bare $_ in this case reads the switch input.
      $owner = $node.Parent
      while ($owner -and $owner -ne $switch -and $owner -isnot [CatchClauseAst] -and $owner -isnot [ScriptBlockExpressionAst] -and $owner -isnot [SwitchStatementAst]) { $owner = $owner.Parent }
      if ($owner -eq $switch) { return @{ Reason = 'reads regex switch input' } }
    } elseif (($node -is [ContinueStatementAst] -or $node -is [BreakStatementAst]) -and -not $node.Label) {
      $p = $node.Parent
      while ($p -ne $switch -and $p -isnot [LoopStatementAst] -and $p -isnot [SwitchStatementAst] -and $p -isnot [ScriptBlockExpressionAst]) { $p = $p.Parent }
      if ($p -eq $switch -or $p -is [ScriptBlockExpressionAst]) { return @{ Reason = 'enrichment has a control transfer' } }
    } else { return @{ Reason = 'enrichment has a control transfer' } }
  }
  $keepIndent = $false
  foreach ($token in $tokens) {
    if ($token.Extent.StartOffset -lt $start -or $token.Extent.EndOffset -gt $end) { continue }
    if ($token.Kind -eq [TokenKind]::Comment -and ($token.Extent.StartOffset -lt $bodyStart -or $token.Extent.EndOffset -gt $bodyEnd)) { return @{ Reason = 'comment on a replaced action' } }
    if ($token.Extent.Text.Contains("`n") -and $token.Kind -in [TokenKind]::HereStringLiteral, [TokenKind]::HereStringExpandable, [TokenKind]::StringLiteral, [TokenKind]::StringExpandable) {
      if ($token.Extent.Text -match '(?<!\r)\n') { return @{ Reason = 'non-CRLF multiline literal' } }
      $keepIndent = $true
    }
  }
  if ($switch.Extent.StartColumnNumber -ne 1 -or $body -notmatch '^\s*\r?\n[\s\S]*\n[ \t]*$' -and $body -notmatch '^\s*$') { return @{ Reason = 'nonstandard source layout' } }
  $body = $body -replace '^\r?\n', '' -replace '\s+\z', ''
  if (-not $keepIndent) { $body = $body -replace '(?m)^  ', '' }
  $replacement = '$TaskUpdate = Get-DumplingsTaskUpdate -Context $this -RecordCheck' + "`r`n"
  if ($body.Length) { $replacement += 'if ($TaskUpdate.NeedsMetadata) {' + "`r`n" + $body + "`r`n}`r`n" }
  $replacement += 'Complete-DumplingsTaskUpdate -Context $this -Update $TaskUpdate -CurrentState $this.CurrentState'
  $new = ($prefix + $replacement + $Text.Substring($end)).ReplaceLineEndings("`r`n")
  $null = [Parser]::ParseInput($new, [ref]$null, [ref]$errors)
  if ($errors) { throw "Generated syntax error: $errors" }
  return @{ Text = $new }
}

$paths = @(rg -i -l 'switch\s+-regex\s*\(\s*\$this\.Check\(' $tasks -g '*.ps1')
if ($LASTEXITCODE -gt 1) { throw 'Could not enumerate task scripts.' }
[array]::Sort($paths, [StringComparer]::Ordinal)
foreach ($path in $paths) {
  $relative = [IO.Path]::GetRelativePath($tasks, $path).Replace('\', '/')
  $text = [IO.File]::ReadAllText($path, $utf8)
  $proposal = Convert-StandardSwitch $text
  if ($proposal.Text) {
    $batch = 'batch-{0:d3}' -f [int](1 + [Math]::Floor($accepted / $BatchSize))
    foreach ($side in 'before', 'after') {
      $target = [IO.Path]::Combine($run, $batch, $side, $relative)
      $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
      if ($side -eq 'before') { [IO.File]::Copy($path, $target) } else { [IO.File]::WriteAllText($target, $proposal.Text, $utf8) }
    }
    $accepted++
  } else { $batch = '' }
  $inventory.Add([pscustomobject]@{ File = $relative; Batch = $batch; Reason = $proposal.Reason })
}
$inventory | Export-Csv -LiteralPath (Join-Path $run inventory.csv) -Encoding utf8NoBOM -NoTypeInformation
$inventory | Group-Object Reason | Sort-Object Count -Descending | Select-Object Count, Name
