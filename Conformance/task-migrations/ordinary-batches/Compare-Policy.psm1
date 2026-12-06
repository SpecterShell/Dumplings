#Requires -Version 7.4
using namespace System.Management.Automation.Language

function Read-StagedLifecycle($Path) {
  $text = [IO.File]::ReadAllText($Path)
  $tokens = $errors = $null
  $ast = [Parser]::ParseInput($text, [ref]$tokens, [ref]$errors)
  if ($errors) { throw "Invalid PowerShell: $($errors[0].Message)" }
  if (!$ast.EndBlock.Unnamed -or $ast.EndBlock.Traps) { throw 'Expected ordinary top-level script statements.' }
  @{ Text = $text; Statements = $ast.EndBlock.Statements; Tokens = $tokens }
}

function Get-BatchReplayPolicy {
  <#
  .SYNOPSIS
    Verify one staged pair and extract executable, provider-free lifecycle suffixes.
  .DESCRIPTION
    Accept the strict three-clause ordinary policy and explicit-current-state completion. The
    migrated assignment can be detached or use -RecordCheck to retain diagnostics before enrichment.
    Source outside the lifecycle must match. Enrichment with a multiline string must match verbatim
    except for boundary blank lines; ordinary enrichment must match after the standard dedent.
  #>
  param ([Parameter(Mandatory)][string]$BeforePath, [Parameter(Mandatory)][string]$AfterPath)
  $before = Read-StagedLifecycle $BeforePath
  $after = Read-StagedLifecycle $AfterPath
  $old = $before.Statements[-1]
  if ($old -isnot [SwitchStatementAst] -or $old.Flags -ne [SwitchFlags]::Regex -or $old.Label -or
    $old.Condition.Extent.Text -ine '$this.Check()' -or $old.Default -or $old.Clauses.Count -ne 3) {
    throw 'Expected a terminal switch -Regex ($this.Check()) with three clauses.'
  }
  $labels = 'New|Changed|Updated', 'Changed|Updated', 'Updated'
  for ($i = 0; $i -lt 3; $i++) {
    $clause = $old.Clauses[$i]
    if ($clause.Item1 -isnot [StringConstantExpressionAst] -or $clause.Item1.Value -cne $labels[$i] -or $clause.Item2.Traps) {
      throw "Unsupported legacy switch clause $i."
    }
  }
  $block = $old.Clauses[0].Item2
  $first = $block.Statements
  $second = $old.Clauses[1].Item2.Statements
  $third = $old.Clauses[2].Item2.Statements
  if ($first.Count -lt 2 -or $first[-2].Extent.Text -ine '$this.Print()' -or $first[-1].Extent.Text -ine '$this.Write()' -or
    $second.Count -ne 1 -or $second[0].Extent.Text -ine '$this.Message()' -or $third.Count -ne 1 -or $third[0].Extent.Text -ine '$this.Submit()') {
    throw 'Unexpected legacy action order or count.'
  }

  $end = $after.Statements[-1]
  if ($end.Extent.Text -cne 'Complete-DumplingsTaskUpdate -Context $this -Update $TaskUpdate -CurrentState $this.CurrentState') {
    throw 'Expected terminal completion with the enriched current state.'
  }
  $guard = $after.Statements[-2]
  $hasGuard = $guard -is [IfStatementAst]
  $assign = if ($hasGuard) { $after.Statements[-3] } else { $guard }
  $assignment = '$TaskUpdate = Get-DumplingsTaskUpdate -Context $this'
  $recordCheck = $assign.Extent.Text -ceq "$assignment -RecordCheck"
  if ($assign -isnot [AssignmentStatementAst] -or (!$recordCheck -and $assign.Extent.Text -cne $assignment)) {
    throw 'Expected one ordinary decision assignment.'
  }
  $prefix = $before.Text.Substring(0, $old.Extent.StartOffset)
  if ($prefix.ReplaceLineEndings("`n") -cne $after.Text.Substring(0, $assign.Extent.StartOffset).ReplaceLineEndings("`n") -or
    $before.Text.Substring($old.Extent.EndOffset).ReplaceLineEndings("`n") -cne $after.Text.Substring($end.Extent.EndOffset).ReplaceLineEndings("`n")) {
    throw 'Discovery prefix or text after the lifecycle changed.'
  }

  $start = $block.Extent.StartOffset + 1
  $print = $first[-2].Extent.StartOffset
  $body = $before.Text.Substring($start, $print - $start)
  if ($before.Text -match '\$(?:\{)?TaskUpdate\b' -or $prefix -match '\$this\.(?:Check|CheckInstallerUpdates|Print|Write|Message|Submit)\s*\(' -or
    $body -match '\$this\.(?:Check|CheckInstallerUpdates|CompleteInstallerUpdates|Print|Write|Message|Submit|ResetMessage|Dispose)\s*\(') {
    throw 'Reserved decision variable or lifecycle call outside the matched actions.'
  }
  if ($block.Find({ param($node)
        if ($node -is [ReturnStatementAst] -or $node -is [ExitStatementAst]) { return $true }
        if ($node -isnot [BreakStatementAst] -and $node -isnot [ContinueStatementAst]) { return $false }
        if ($node.Label) { return $true }
        for ($owner = $node.Parent; $owner -and $owner -ne $block; $owner = $owner.Parent) {
          if ($owner -is [ScriptBlockExpressionAst]) { break }
          if ($owner -is [LoopStatementAst] -or $owner -is [SwitchStatementAst]) { return $false }
        }
        return $true
      }, $true)) { throw 'Enrichment contains a control transfer that is not local to an inner loop or switch.' }
  $verbatim = $false
  foreach ($token in $before.Tokens) {
    if ($token.Extent.StartOffset -lt $old.Extent.StartOffset -or $token.Extent.EndOffset -gt $old.Extent.EndOffset) { continue }
    $inBody = $token.Extent.StartOffset -ge $start -and $token.Extent.EndOffset -le $print
    if ($token.Kind -eq 'Comment' -and !$inBody) { throw 'Comment on a legacy action.' }
    if ($token.Kind -in 'HereStringLiteral', 'HereStringExpandable', 'StringLiteral', 'StringExpandable' -and $token.Text -match '[\r\n]') {
      if (!$inBody) { throw 'Multiline string outside enrichment.' }
      $verbatim = $true
    }
  }
  # Strip only whole blank lines, never spaces on a line that contains code or literal text.
  $boundaryLines = '\A(?:[ \t]*(?:\r\n|\n|\r))+|(?:(?:\r\n|\n|\r)[ \t]*)+\z'
  $expectedBody = if ($verbatim) { $body -creplace $boundaryLines, '' }
  else { ($body.ReplaceLineEndings("`n").TrimEnd() -creplace '^\n', '') -creplace '(?m)^  ', '' }
  $hasEnrichment = $first.Count -gt 2
  $marker = if ($hasEnrichment) { 'Invoke-FixtureEnrichment $this' } else { '' }
  if ($hasGuard) {
    if ($guard.Clauses.Count -ne 1 -or $guard.ElseClause -or $guard.Clauses[0].Item1.Extent.Text -cne '$TaskUpdate.NeedsMetadata') {
      throw 'Unsupported enrichment guard.'
    }
    $newBody = $guard.Clauses[0].Item2
    $from = $newBody.Extent.StartOffset + 1
    $to = $newBody.Extent.EndOffset - 1
    $actualBody = $after.Text.Substring($from, $to - $from)
    if ($verbatim) {
      if (!($actualBody -creplace $boundaryLines, '').Equals($expectedBody, [StringComparison]::Ordinal)) { throw 'Multiline enrichment must match verbatim.' }
    } elseif (($actualBody.ReplaceLineEndings("`n").TrimEnd() -creplace '^\n', '') -cne $expectedBody) {
      throw 'Enrichment differs beyond the expected dedent.'
    }
    if ($newBody.Traps -or $newBody.Statements.Count -ne ($first.Count - 2)) { throw 'Unexpected enrichment statements.' }
    $afterSuffix = $after.Text.Substring($assign.Extent.StartOffset, $from - $assign.Extent.StartOffset) +
    "`n$marker`n" + $after.Text.Substring($to, $end.Extent.EndOffset - $to)
  } else {
    if ($expectedBody -or $hasEnrichment) { throw 'Missing guarded enrichment.' }
    $afterSuffix = $after.Text.Substring($assign.Extent.StartOffset, $end.Extent.EndOffset - $assign.Extent.StartOffset)
  }

  foreach ($token in $after.Tokens) {
    if ($token.Kind -eq 'Comment' -and $token.Extent.StartOffset -ge $assign.Extent.StartOffset -and
      $token.Extent.EndOffset -le $end.Extent.EndOffset -and (!$hasGuard -or $token.Extent.StartOffset -lt $from -or $token.Extent.EndOffset -gt $to)) {
      throw 'Unexpected comment in the generated lifecycle.'
    }
  }
  $beforeSuffix = $before.Text.Substring($old.Extent.StartOffset, $start - $old.Extent.StartOffset) +
  "`n$marker`n" + $before.Text.Substring($print, $old.Extent.EndOffset - $print)
  # Only the masked suffix is rebound. Keep the staged sources and legacy oracle byte-for-byte.
  $currentSuffix = 'param($Context)' + "`n" + $afterSuffix.ReplaceLineEndings("`n").Replace('$this', '$Context')
  return @{ Before = $beforeSuffix.ReplaceLineEndings("`n"); After = $currentSuffix; Enrich = $hasEnrichment; RecordCheck = $recordCheck }
}

Export-ModuleMember -Function Get-BatchReplayPolicy
