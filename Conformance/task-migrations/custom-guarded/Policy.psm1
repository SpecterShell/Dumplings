#Requires -Version 7.4
using namespace System.Management.Automation.Language

function Get-CustomGuardedPolicy {
  <#
  .SYNOPSIS
    Inventory exact legacy switches and stage only self-contained submission gates.
  #>
  param([Parameter(Mandatory)][string]$Text)
  $ast = [Parser]::ParseInput($Text, [ref]$null, [ref]$null)
  $switches = @($ast.FindAll({ param($n)
        $n -is [SwitchStatementAst] -and $n.Clauses.Count -eq 3 -and
        ($n.Clauses.Item1.Value -join ';') -ceq 'New|Changed|Updated;Changed|Updated;Updated'
      }, $true))
  if ($switches.Count -ne 1) { return }
  $s = $switches[0]
  $third = $s.Clauses[2].Item2.Extent.Text
  $group = if ($s.Extent.Text -match 'Use-(Mutex|Monitor|Semaphore)') { 'lock' }
  elseif ($third -match 'ResetMessage') { 'archive-resubmission' }
  elseif ($third -match 'WinGetNewPackageIdentifier') { 'identity-change' }
  elseif ($third -match 'Major version update|WinGet package needs to be updated') { 'major-gate' }
  elseif ($third -match 'manual submission') { 'manual-warning' }
  elseif ($s.Clauses[2].Item2.Statements.Count -gt 1) { 'submission-side-effects' }
  else { 'custom-enrichment' }
  $result = @{ Group = $group; Reason = 'Distinct workflow requires an unmasked offline fixture'; Switch = $s }
  if ($group -notin 'major-gate', 'manual-warning', 'archive-resubmission') { return $result }
  if ($s -ne $ast.EndBlock.Statements[-1] -or $s.Flags -ne [SwitchFlags]::Regex -or
    $s.Condition.Extent.Text -cne '$this.Check()' -or $s.Default -or $s.Label) {
    $result.Reason = 'Not a terminal ordinary regex check'; return $result
  }
  $first = $s.Clauses[0].Item2.Statements
  if ($first.Count -lt 2 -or $first[-2].Extent.Text -cne '$this.Print()' -or
    $first[-1].Extent.Text -cne '$this.Write()' -or
    $s.Clauses[1].Item2.Statements.Count -ne 1 -or
    $s.Clauses[1].Item2.Statements[0].Extent.Text -cne '$this.Message()') {
    $result.Reason = 'Nonstandard write/message effects'; return $result
  }
  $prefix = $Text.Substring(0, $s.Extent.StartOffset)
  if ($prefix -match '\$this\.(Check|Message|Submit|Write)\s*\(' -or $Text -match '\$TaskUpdate\b') {
    $result.Reason = 'Prior lifecycle operation or reserved variable'; return $result
  }
  # Only these guard dependencies are supplied by the matrix. Other guards stay untouched.
  if ($group -eq 'major-gate') {
    $guard = $s.Clauses[2].Item2.Statements
    if ($guard.Count -ne 1 -or $guard[0] -isnot [IfStatementAst] -or
      $guard[0].Clauses.Count -ne 1 -or !$guard[0].ElseClause -or
      $guard[0].ElseClause.Statements.Count -ne 1 -or
      $guard[0].ElseClause.Statements[0].Extent.Text -cne '$this.Submit()' -or
      $guard[0].Clauses[0].Item1.Extent.Text -notmatch '^\$this.CurrentState.Version.Split|^"20\$') {
      $result.Reason = 'Guard needs source-specific fixture'; return $result
    }
  }
  $from = $s.Clauses[0].Item2.Extent.StartOffset + 1
  $to = $first[-2].Extent.StartOffset
  $body = $Text.Substring($from, $to - $from)
  if ($body -match '\$this\.(Check|Write|Message|Submit|ResetMessage)\s*\(') {
    $result.Reason = 'Enrichment contains lifecycle effects'; return $result
  }
  $masked = $Text.Substring($s.Extent.StartOffset, $from - $s.Extent.StartOffset) +
  "`r`n    Invoke-GuardedEnrichment `$this`r`n    " + $Text.Substring($to, $s.Extent.EndOffset - $to)
  $replacement = $s.Extent.Text
  $calls = @($s.FindAll({ param($n) $n -is [InvokeMemberExpressionAst] -and
        $n.Expression.Extent.Text -ceq '$this' -and $n.Arguments.Count -eq 0 -and
        $n.Member.Value -cin @('Write', 'Message', 'Submit') }, $true))
  foreach ($call in $calls | Sort-Object { $_.Extent.StartOffset } -Descending) {
    $command = switch -Exact ($call.Member.Value) {
      Write { 'Write-DumplingsTaskState -Context $this' }
      Message { 'Send-DumplingsTaskMessage -Context $this -FollowLog' }
      Submit { 'Submit-DumplingsTaskManifest -Context $this' }
    }
    $offset = $call.Extent.StartOffset - $s.Extent.StartOffset
    $replacement = $replacement.Remove($offset, $call.Extent.Text.Length).Insert($offset, $command)
    $masked = $masked.Replace($call.Extent.Text, $command)
  }
  $header = '$TaskUpdate = Get-DumplingsTaskUpdate -Context $this -RecordCheck' + "`r`n"
  $new = $header + $replacement.Replace('switch -Regex ($this.Check())', 'switch -Regex ($TaskUpdate.StatusFlags -join ''|'')')
  $afterMasked = $header + $masked.Replace('switch -Regex ($this.Check())', 'switch -Regex ($TaskUpdate.StatusFlags -join ''|'')')
  # Reconstruct the old masked lifecycle independently of the rewritten commands.
  $beforeMasked = $Text.Substring($s.Extent.StartOffset, $from - $s.Extent.StartOffset) +
  "`r`n    Invoke-GuardedEnrichment `$this`r`n    " + $Text.Substring($to, $s.Extent.EndOffset - $to)
  $result.After = $prefix + $new + $Text.Substring($s.Extent.EndOffset)
  $result.BeforeReplay = $beforeMasked
  $result.AfterReplay = $afterMasked
  $result.Reason = ''
  return $result
}
Export-ModuleMember -Function Get-CustomGuardedPolicy
