using namespace System.Management.Automation.Language

# Archived proposals predate the removal of the task methods. Translate just
# their remaining presentation and message-session calls at the replay boundary.
function ConvertTo-NativeCustomReplay([scriptblock]$Code) {
  $text = $Code.ToString()
  $ast = [Parser]::ParseInput($text, [ref]$null, [ref]$null)
  $calls = $ast.FindAll({
      param($node)
      $node -is [InvokeMemberExpressionAst] -and
      $node.Expression -is [VariableExpressionAst] -and $node.Expression.VariablePath.UserPath -ieq 'this' -and
      $node.Member -is [StringConstantExpressionAst] -and $node.Member.Value -iin 'Print', 'Log', 'ResetMessage'
    }, $true)
  foreach ($call in ($calls | Sort-Object { $_.Extent.StartOffset } -Descending)) {
    $replacement = if ($call.Member.Value -ieq 'Print' -and !$call.Arguments.Count) {
      'Show-DumplingsTaskState -Context $this'
    } elseif ($call.Member.Value -ieq 'ResetMessage' -and !$call.Arguments.Count) {
      'Reset-DumplingsTaskMessage -Context $this'
    } elseif ($call.Member.Value -ieq 'Log' -and $call.Arguments.Count -in 1, 2) {
      'Write-DumplingsTaskLog -Context $this -Message (' + $call.Arguments[0].Extent.Text + ')' +
      $(if ($call.Arguments.Count -eq 2) { ' -Level (' + $call.Arguments[1].Extent.Text + ')' })
    } else { throw "Unrecognized replay call: $($call.Extent.Text)" }
    $text = $text.Remove($call.Extent.StartOffset, $call.Extent.Text.Length).Insert($call.Extent.StartOffset, $replacement)
  }
  [scriptblock]::Create($text)
}
