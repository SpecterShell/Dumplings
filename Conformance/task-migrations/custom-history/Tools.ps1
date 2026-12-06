#Requires -Version 7.4
function Get-HistorySwitch([string]$Source) {
  <#
  .SYNOPSIS
    Return the single five-clause history switch AST, or nothing when it is absent.
  #>
  $errors = $null
  $ast = [Management.Automation.Language.Parser]::ParseInput($Source, [ref]$null, [ref]$errors)
  if ($errors.Count) { throw ($errors -join "`n") }
  $switches = @($ast.FindAll({ param($node)
        $node -is [Management.Automation.Language.SwitchStatementAst] -and
        $node.Clauses.Count -eq 5 -and $node.Extent.Text -match '\$OldReleases.Contains'
      }, $true))
  if ($switches.Count -gt 1) { throw 'Multiple matching switches in one script' }
  if ($switches.Count) { return $switches[0] }
}

function Convert-HistoryScript([string]$Source) {
  <#
  .SYNOPSIS
    Generate the explicit-command proposal without changing metadata or surrounding source.
  #>
  $switch = Get-HistorySwitch $Source
  if ($switch.Condition.Extent.Text -cne '$this.Check()') { throw 'Unexpected comparison expression' }
  $body = $switch.Extent.Text.Replace('$this.Check()', '$HistoryUpdate.StatusFlags -join ''|''')
  $body = $body.Replace('$this.Write()', 'Write-DumplingsTaskState -Context $this')
  $body = $body.Replace('$this.Message()', 'Send-DumplingsTaskMessage -Context $this -FollowLog')
  $newline = $Source.Contains("`r`n") ? "`r`n" : "`n"
  $replacement = '$HistoryUpdate = Get-DumplingsTaskUpdate -Context $this -CurrentState $this.CurrentState -RecordCheck' + $newline + $body
  return $Source.Substring(0, $switch.Extent.StartOffset) + $replacement + $Source.Substring($switch.Extent.EndOffset)
}

function Get-PolicyReplay([string]$Source) {
  <#
  .SYNOPSIS
    Build an instrumented policy scriptblock with opaque metadata stand-ins.
  .DESCRIPTION
    Offsets are relative to the original switch extent. Replacements run backwards.
    History mutation, write gates, predicates and effect commands remain executable.
  #>
  $switch = Get-HistorySwitch $Source
  $text = $switch.Extent.Text
  # Metadata expressions are not source-discovery fixtures. Preserve their order as opaque steps.
  $statements = @($switch.Clauses[0].Item2.Statements)
  for ($i = $statements.Count - 1; $i -ge 0; $i--) {
    $statement = $statements[$i]
    $original = $statement.Extent.Text
    if ($original -match '^if \(\$Global:DumplingsPreference.Contains') { continue }
    if ($original -match '^\$OldReleases\[') {
      $replacement = '$events.Add(''HistoryMutation''); $OldReleases[$this.CurrentState.Version] = [ordered]@{ ReleaseTime = ''2026-01-02'' }'
    } else {
      $replacement = '$events.Add(''Metadata:' + $i + '''); if ($Failure -eq ''Metadata'') { throw ''fixture metadata failure'' }; if ($Failure -eq ''Return'') { $events.Add(''Return''); return }; $this.CurrentState.ReleaseTime = ''2026-01-02'''
    }
    $start = $statement.Extent.StartOffset - $switch.Extent.StartOffset
    $text = $text.Remove($start, $statement.Extent.EndOffset - $statement.Extent.StartOffset).Insert($start, $replacement)
  }
  $text = $text.Replace('$OldReleases | ConvertTo-Yaml', '$events.Add(''HistoryWrite''); if ($Failure -eq ''HistoryWrite'') { throw ''fixture history write failure'' }; $OldReleases | ConvertTo-Yaml')
  $text = $text.Replace('$this.Print()', '$events.Add(''Print''); $this.Print()')
  $text = $text.Replace('$this.Write()', '$events.Add(''StateWrite''); $this.Write()')
  $text = $text.Replace('Write-DumplingsTaskState -Context $this', '$events.Add(''StateWrite''); Write-DumplingsTaskState -Context $this')
  $text = $text.Replace('$this.Message()', '$events.Add(''Message''); $this.Message()')
  $text = $text.Replace('Send-DumplingsTaskMessage -Context $this -FollowLog', '$events.Add(''Message''); Send-DumplingsTaskMessage -Context $this -FollowLog')
  if ($switch.Condition.Extent.Text -ne '$this.Check()') {
    $text = '$HistoryUpdate = Get-DumplingsTaskUpdate -Context $this -CurrentState $this.CurrentState -RecordCheck' + "`n" + $text
  }
  return [scriptblock]::Create($text + "`n" + '$events.Add(''End'')')
}
