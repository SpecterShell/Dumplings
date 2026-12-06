#Requires -Version 7.4
Describe 'Guarded migration eligibility' {
  BeforeAll {
    Import-Module "$PSScriptRoot/Policy.psm1" -Force
    $source = @'
$this.CurrentState.Version = '2.0'
switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    $this.Print()
    $this.Write()
  }
  'Changed|Updated' {
    $this.Message()
  }
  'Updated' {
    if ($this.CurrentState.Version.Split('.')[0] -ne $this.Config.WinGetIdentifier.Split('.')[-1]) {
      $this.Log('Major version update. The WinGet package needs to be updated', 'Error')
    } else {
      $this.Submit()
    }
  }
}
'@
  }
  It 'keeps the guard, regex cascade and explicit log-following semantics' {
    $p = Get-CustomGuardedPolicy $source
    $p.After | Should -Match '\-RecordCheck'
    $p.After | Should -Match 'Send-DumplingsTaskMessage -Context \$this -FollowLog'
    $p.After | Should -Not -Match 'Complete-DumplingsTaskUpdate'
    $p.After | Should -Match ([regex]::Escape("if (`$this.CurrentState.Version.Split('.')[0] -ne `$this.Config.WinGetIdentifier.Split('.')[-1])"))
    $errors = $null
    $null = [Management.Automation.Language.Parser]::ParseInput($p.After, [ref]$null, [ref]$errors)
    $errors | Should -BeNullOrEmpty
  }
  It 'does not own altered regex text or extra clauses' {
    Get-CustomGuardedPolicy ($source.Replace('New|Changed|Updated', 'New|Updated|Changed')) | Should -BeNullOrEmpty
    Get-CustomGuardedPolicy ($source.Replace("  'Updated' {", "  'Other' { }`n  'Updated' {")) | Should -BeNullOrEmpty
  }
  It 'preserves prior effects and source-bound gates' {
    (Get-CustomGuardedPolicy ('$this.Message()' + "`n" + $source)).After | Should -BeNullOrEmpty
    (Get-CustomGuardedPolicy ($source.Replace("`$this.CurrentState.Version.Split('.')[0]", '$Object1.major'))).After | Should -BeNullOrEmpty
  }
  It 'preserves nonstandard write paths' {
    (Get-CustomGuardedPolicy ($source.Replace('$this.Write()', 'if ($ToWrite) { $this.Write() }'))).After | Should -BeNullOrEmpty
  }
}
