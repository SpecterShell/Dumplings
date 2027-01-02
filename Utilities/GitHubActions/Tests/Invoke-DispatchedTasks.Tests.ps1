BeforeAll {
  $Script:DispatchedTasksScript = Join-Path $PSScriptRoot '..' 'Invoke-DispatchedTasks.ps1'
  $Script:RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..' '..' '..'))
}

Describe 'GitHub Actions dispatched task parameters' {
  It 'forwards a TargetVersion override to the runner preferences' {
    $Resolved = & $Script:DispatchedTasksScript -RawParams "-Name 'ByteDance.Doubao' -TargetVersion '1.57.7'" -RepoRoot $Script:RepoRoot -ResolveOnly
    $Resolved.PreferenceBound['TargetVersion'] | Should -BeExactly '1.57.7'
    $Params = @($Resolved.Params)
    $Index = [Array]::IndexOf($Params, '-TargetVersion')
    $Index | Should -BeGreaterOrEqual 0
    $Params[$Index + 1] | Should -BeExactly '1.57.7'
  }

  It 'rejects a TargetVersion that is not a version literal' {
    { & $Script:DispatchedTasksScript -RawParams "-Name 'ByteDance.Doubao' -TargetVersion '../1.57.7'" -RepoRoot $Script:RepoRoot -ResolveOnly } |
      Should -Throw -ExpectedMessage "*'-TargetVersion' requires a version literal*"
  }

  It 'requires TargetVersion to be a string literal' {
    { & $Script:DispatchedTasksScript -RawParams "-Name 'ByteDance.Doubao' -TargetVersion `$env:TargetVersion" -RepoRoot $Script:RepoRoot -ResolveOnly } |
      Should -Throw -ExpectedMessage "*'-TargetVersion' requires a string literal*"
  }
}
