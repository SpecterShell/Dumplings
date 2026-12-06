using namespace System.Management.Automation.Language

function Get-SingleProposal($Source) {
  $tokens = $errors = $null
  $ast = [Parser]::ParseInput($Source, [ref]$tokens, [ref]$errors)
  if ($errors) { throw $errors[0].Message }
  $switches = @($ast.FindAll({
        param($node)
        $node -is [SwitchStatementAst] -and $node.Clauses.Count -eq 1 -and
        $node.Clauses[0].Item1 -is [StringConstantExpressionAst] -and
        $node.Clauses[0].Item1.Value -ceq 'Updated|Rollbacked'
      }, $true))
  if (!$switches.Count) { return }
  $switch = $switches[0]
  $prefix = $Source.Substring(0, $switch.Extent.StartOffset)
  if ($switches.Count -ne 1 -or $switch -ne $ast.EndBlock.Statements[-1] -or !$switch.Default -or
    !$ast.EndBlock.Unnamed -or $ast.EndBlock.Traps -or $switch.Label -or
    $switch.Flags -ne [SwitchFlags]::Regex -or $switch.Condition.Extent.Text -cne '$this.Check()') {
    return @{ Reason = 'nonterminal or unsupported switch' }
  }
  if ($Source -match '\bCustomSingleUpdate\b' -or $prefix -match '\$this\.(?:Check\s*\(|CheckInstallerUpdates|CompleteInstallerUpdates|MessageEnabled|PendingTaskUpdate|Status(?!\.Contains\s*\()|LastState\s*=)') {
    return @{ Reason = 'prior decision, status or messaging state not proven' }
  }
  foreach ($node in $ast.FindAll({
        param($n)
        $n -is [InvokeMemberExpressionAst] -and $n.Extent.Text -imatch '^\$this\.Message\s*\(\s*\)$'
      }, $true)) {
    if ($node.Extent.StartOffset -ge $switch.Extent.StartOffset) { continue }
    # Prefix notifications must be in branches that return before the switch.
    $owner = $node.Parent.Parent.Parent
    if ($owner -isnot [StatementBlockAst] -or $owner.Parent -isnot [IfStatementAst] -or
      $owner.Statements[-1] -isnot [ReturnStatementAst]) {
      return @{ Reason = 'prefix notification may still be following logs' }
    }
  }
  $commands = [ordered]@{
    '$this.Write()'   = 'Write-DumplingsTaskState -Context $this'
    '$this.Message()' = 'Send-DumplingsTaskMessage -Context $this -FollowLog'
    '$this.Submit()'  = 'Submit-DumplingsTaskManifest -Context $this'
  }
  $edits = [Collections.Generic.List[object]]::new()
  $kind = foreach ($block in @($switch.Clauses[0].Item2, $switch.Default)) {
    $steps = @($block.Statements)
    if ($block.Traps) { return @{ Reason = 'branch trap' } }
    if ($block -eq $switch.Default) {
      if ($steps.Count -lt 2 -or $steps[0].Extent.Text -cnotmatch '^\$this\.Log\(''The (?:ETag and the SHA256|ETag and the hash|Last Modified and the SHA256|hash|Content Length and the SHA256|SHA256) ha(?:s|ve) changed, but the version is not'', ''Info''\)$' -or
        $steps[1].Extent.Text -cne '$this.Config.IgnorePRCheck = $true') {
        return @{ Reason = 'unreviewed default prelude' }
      }
      $steps = @($steps | Select-Object -Skip 2)
    }
    $policy = foreach ($step in $steps) {
      $code = $step.Extent.Text
      if ($code -cin @('$this.Print()', '$this.Write()', '$this.Message()', '$this.Submit()')) {
        if ($commands.Contains($code)) {
          $edits.Add(@{ Start = $step.Extent.StartOffset; Length = $code.Length; Text = $commands[$code] })
        }
        $code
      } elseif ($code -ceq '$this.CurrentState.Installer | ForEach-Object -Process { $_.InstallerUrl += "?t=$(Get-Date -Format ''yyyyMMdd'')" }') {
        'cache-bust'
      } else { 'unknown' }
    }
    switch -CaseSensitive ($policy -join ';') {
      '$this.Print();$this.Write();$this.Message();$this.Submit()' { 'plain' }
      '$this.Print();$this.Write();cache-bust;$this.Message();$this.Submit()' { 'cache-bust' }
      default { return @{ Reason = 'unreviewed action or control flow' } }
    }
  }
  $condition = $switch.Condition.Extent
  $edits.Add(@{ Start = $condition.StartOffset; Length = $condition.Text.Length; Text = '$CustomSingleUpdate.StatusFlags -join ''|''' })
  $suffix = $switch.Extent.Text
  foreach ($edit in ($edits | Sort-Object Start -Descending)) {
    $at = $edit.Start - $switch.Extent.StartOffset
    $suffix = $suffix.Remove($at, $edit.Length).Insert($at, $edit.Text)
  }
  $newline = $Source.Contains([string][char]13) ? [Environment]::NewLine : [string][char]10
  $decision = '$CustomSingleUpdate = Get-DumplingsTaskUpdate -Context $this -RecordCheck'
  $after = $null
  if (($kind -join '/') -ceq 'plain/plain') {
    $matched = $switch.Clauses[0]
    $comments = @($tokens.Where({
          $_.Kind -eq 'Comment' -and $_.Extent.StartOffset -ge $switch.Extent.StartOffset -and
          $_.Extent.EndOffset -le $switch.Extent.EndOffset
        }))
    # Consolidate only the two case header comments; other layouts retain the switch.
    if ($comments.Count -eq 2 -and $comments[0].Text.StartsWith('# Case ') -and $comments[1].Text.StartsWith('# Case ') -and
      $comments[0].Extent.EndOffset -lt $matched.Item1.Extent.StartOffset -and
      $comments[1].Extent.StartOffset -gt $matched.Item2.Extent.EndOffset -and
      $comments[1].Extent.EndOffset -lt $switch.Default.Extent.StartOffset -and
      !($comments.Text -match '[\r\n]')) {
      $lines = @(
        $comments[0].Text
        $decision
        'if (($CustomSingleUpdate.StatusFlags -join ''|'') -notmatch ''Updated|Rollbacked'') {'
        '  ' + $comments[1].Text
        '  ' + $switch.Default.Statements[0].Extent.Text
        '  ' + $switch.Default.Statements[1].Extent.Text
        '}'
        '$this.Print()'
        $commands['$this.Write()']
        $commands['$this.Message()']
        $commands['$this.Submit()']
      )
      $after = $lines -join $newline
    }
  }
  if (!$after) { $after = $decision + $newline + $suffix }
  $proposal = $prefix + $after + $Source.Substring($switch.Extent.EndOffset)
  $null = [scriptblock]::Create($proposal)
  @{ Before = $switch.Extent.Text; After = $after; Kind = $kind -join '/'; Proposal = $proposal }
}

function Assert-SingleProposal($Source, $Candidate) {
  $plan = Get-SingleProposal $Source
  if (!$plan -or $plan.Reason -or $Candidate -cne $plan.Proposal) {
    throw 'Candidate does not match the allowlisted lifecycle rewrite.'
  }
  $plan
}
