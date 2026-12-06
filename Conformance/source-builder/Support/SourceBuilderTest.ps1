# SPDX-License-Identifier: MIT

function Invoke-SourceBuilderTestTool ($Executable, [string[]]$Arguments, $WorkingDirectory, [switch]$PassThru) {
  $start = [Diagnostics.ProcessStartInfo]::new($Executable)
  $start.WorkingDirectory = $WorkingDirectory
  $start.UseShellExecute = $false
  $start.CreateNoWindow = $true
  $start.RedirectStandardOutput = $true
  $start.RedirectStandardError = $true
  foreach ($argument in $Arguments) { $start.ArgumentList.Add($argument) }
  $process = [Diagnostics.Process]::Start($start)
  try {
    $stdout = $process.StandardOutput.ReadToEndAsync()
    $stderr = $process.StandardError.ReadToEndAsync()
    if (!$process.WaitForExit(30000)) {
      $process.Kill($true)
      throw "Timed out: $Executable $($Arguments -join ' ')"
    }
    $result = [pscustomobject]@{
      ExitCode = $process.ExitCode
      StdOut   = $stdout.GetAwaiter().GetResult()
      StdErr   = $stderr.GetAwaiter().GetResult()
    }
    if ($PassThru) { return $result }
    if ($result.ExitCode) {
      throw "Exit $($result.ExitCode): $Executable $($Arguments -join ' ')`n$($result.StdErr)"
    }
    $result.StdOut
  } finally { $process.Dispose() }
}

function Get-StagedFileFingerprint ([string]$Stage) {
  Get-ChildItem -LiteralPath $Stage -File -Recurse | Sort-Object FullName | ForEach-Object {
    "$([IO.Path]::GetRelativePath($Stage, $_.FullName)): $((Get-FileHash -LiteralPath $_.FullName).Hash)"
  }
}
