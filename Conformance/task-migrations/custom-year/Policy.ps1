#Requires -Version 7.4
using namespace System.Management.Automation.Language

function Get-YearTailDigest([string]$Text) {
  [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Text.ReplaceLineEndings("`n"))))
}

function Get-YearProposal([string]$Source) {
  $errors = $null
  $ast = [Parser]::ParseInput($Source, [ref]$null, [ref]$errors)
  if ($errors) { throw $errors[0].Message }
  $switch = $ast.EndBlock.Statements[-1]
  $start = $Source.IndexOf('# Case 0: Force submit the manifest', [StringComparison]::Ordinal)
  if ($start -lt 0 -or $switch -isnot [SwitchStatementAst] -or $switch.Label -or $switch.Flags -ne [SwitchFlags]::Regex -or
    $switch.Condition.Extent.Text -cne '$this.Check()' -or $switch.Clauses.Count -ne 1 -or
    $switch.Clauses[0].Item1.Value -cne 'Updated|Rollbacked' -or !$switch.Default -or $Source -match '\$\{?TaskUpdate\b') {
    throw 'Not the terminal Altova year-renaming switch.'
  }

  $offset = $switch.Extent.StartOffset
  $prefix = $Source.Substring(0, $offset)
  $guards = $prefix.Substring($start)
  # All 30 frozen scripts have the same guard and switch text. Only this reviewed tail is executed offline.
  if ((Get-YearTailDigest $guards) -cne '8AACDA3992CA04C519B2594A7F720A08F1EE17102A8288039428A28B738C05A6' -or
    (Get-YearTailDigest $Source.Substring($offset)) -cne 'D0B7D68B23A58A9D80F9393A1FADBF5005E83AC56BBCAFA4C3D92B07ADC5459F') {
    throw 'Guard or year-renaming tail differs from the reviewed original snapshot.'
  }
  $common = @($switch.Clauses[0].Item2.Statements.Extent.Text)
  $fallback = @($switch.Default.Statements.Extent.Text)
  if (($common -join "`n") -cne ($fallback[2..($fallback.Count - 1)] -join "`n")) {
    throw 'The branches differ beyond the same-version rebuild prelude.'
  }
  $nl = $Source.Contains("`r`n") ? "`r`n" : "`n"
  $rename = $common[3] -creplace '(?m)^  ', ''
  $replacement = @(
    '$TaskUpdate = Get-DumplingsTaskUpdate -Context $this -RecordCheck'
    'if (($TaskUpdate.StatusFlags -join ''|'') -notmatch ''Updated|Rollbacked'') {'
    '  # The hash changed without a version change'
    '  ' + $fallback[0]
    '  ' + $fallback[1]
    '}'
    ''
    '$this.Print()'
    'Write-DumplingsTaskState -Context $this'
    'Send-DumplingsTaskMessage -Context $this -FollowLog'
    $rename
    'Submit-DumplingsTaskManifest -Context $this'
  ) -join $nl
  $trailing = $Source.Substring($switch.Extent.EndOffset)
  $candidate = $prefix + $replacement + $trailing
  $null = [Parser]::ParseInput($candidate, [ref]$null, [ref]$errors)
  if ($errors) { throw $errors[0].Message }
  @{ Candidate = $candidate; Before = $Source.Substring($start); After = $guards + $replacement + $trailing }
}
