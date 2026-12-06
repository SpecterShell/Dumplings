#Requires -Version 7.4
using namespace System.Management.Automation.Language

function Get-CustomActionPolicy($Text) {
  $tokens = $errors = $null
  $ast = [Parser]::ParseInput($Text, [ref]$tokens, [ref]$errors)
  $switches = $ast.FindAll({
      param($node)
      $node -is [SwitchStatementAst] -and $node.Flags -eq [SwitchFlags]::Regex -and
      $node.Condition.Extent.Text -ieq '$this.Check()' -and
      ($node.Clauses.Count -eq 2 -or ($node.Clauses.Count -eq 3 -and $node.Clauses[0].Item1.Value -ceq 'New|Changed|Updated|Rollbacked'))
    }, $true)
  if (!$switches.Count) { return }
  $switch = $switches[0]
  $prefix = $Text.Substring(0, $switch.Extent.StartOffset)
  if ($errors -or $switches.Count -ne 1 -or $switch -ne $ast.EndBlock.Statements[-1] -or $switch.Default -or $switch.Label -or
    $Text -match '\$\{?TaskUpdate\b' -or $prefix -match '\$this\.(?:Check\w*|Print|Write|Message|Submit)\s*\(|\$this\.(?:Status|MessageEnabled)\s*(?:=|\.\s*(?!Contains\b)\w+\()') {
    throw 'Not a standalone, terminal custom check.'
  }
  $nl = $Text.Contains("`r`n") ? "`r`n" : "`n"
  $migration = @(@{ Offset = $switch.Condition.Extent.StartOffset; Length = '$this.Check()'.Length; Value = '$TaskUpdate.StatusFlags -join ''|''' })
  $strip = @()
  $clauses = foreach ($clause in $switch.Clauses) {
    $label = $clause.Item1
    $block = $clause.Item2
    if ($label -isnot [StringConstantExpressionAst] -or $label.Value -cnotmatch '^(New|Changed|Updated|Rollbacked)(\|(New|Changed|Updated|Rollbacked))*$' -or $block.Traps) {
      throw 'Unsupported clause label or trap.'
    }
    $actions = @()
    $enrichment = @()
    foreach ($statement in $block.Statements) {
      $extent = $statement.Extent
      if ($extent.Text -cmatch '^\$this\.(Print|Write|Message|Submit)\(\)$') {
        $action = $Matches[1]
        $actions += $action
        $replacement = switch ($action) {
          Write { 'Write-DumplingsTaskState -Context $this' }
          Message { 'Send-DumplingsTaskMessage -Context $this -FollowLog' }
          Submit { 'Submit-DumplingsTaskManifest -Context $this' }
        }
        if ($replacement) { $migration += @{ Offset = $extent.StartOffset; Length = $extent.Text.Length; Value = $replacement } }
      } else {
        if ($actions.Count -or $extent.Text -match '\$this\.(?:Check\w*|Print|Write|Message|Submit|ResetMessage|Dispose)\s*\(' -or
          $statement.Find({
              param($n)
              if ($n -is [ReturnStatementAst] -or $n -is [ExitStatementAst]) { return $true }
              if ($n -isnot [BreakStatementAst] -and $n -isnot [ContinueStatementAst]) { return $false }
              if (!$n.Label) {
                for ($owner = $n.Parent; $owner -and $owner -ne $block; $owner = $owner.Parent) {
                  if ($owner -is [ScriptBlockExpressionAst]) { break }
                  if ($owner -is [LoopStatementAst] -or $owner -is [SwitchStatementAst]) { return $false }
                }
              }
              return $true
            }, $true)) {
          throw 'Enrichment has nested effects or control transfers, or follows an effect.'
        }
        $enrichment += $statement
      }
    }
    if (!$actions.Count) { throw 'Clause has no verified direct effects.' }
    if ($enrichment.Count) {
      $start = $block.Extent.StartOffset + 1
      $strip += @{ Offset = $start; Length = $block.Statements[$enrichment.Count].Extent.StartOffset - $start; Value = "${nl}    Invoke-FixtureEnrichment `$this${nl}    " }
    }
    "$($label.Value):$($actions -join ',')"
  }
  $start = $switch.Extent.StartOffset
  $assignment = @{ Offset = $start; Length = 0; Value = '$TaskUpdate = Get-DumplingsTaskUpdate -Context $this -RecordCheck' + $nl }
  $suffix = $switch.Extent.Text
  @{
    Key       = $clauses -join ';'
    Candidate = Edit-CustomActionText $Text ($migration + $assignment)
    Before    = Edit-CustomActionText $suffix $strip $start
    After     = Edit-CustomActionText $suffix ($strip + $migration + $assignment) $start
    Enrich    = [bool]$strip.Count
  }
}

function Edit-CustomActionText($Text, $Edits, $Base = 0) {
  foreach ($edit in ($Edits | Sort-Object { $_.Offset } -Descending)) {
    $index = $edit.Offset - $Base
    $Text = $Text.Remove($index, $edit.Length).Insert($index, $edit.Value)
  }
  $Text
}
