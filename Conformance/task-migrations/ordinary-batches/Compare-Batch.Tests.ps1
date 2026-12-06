#Requires -Version 7.4
Describe 'Batch lifecycle gate' -Tag Unit, Offline {
  BeforeAll {
    Import-Module "$PSScriptRoot/Compare-Policy.psm1" -Force
    $beforeText = @'
$this.CurrentState.Version = Get-NeverRunProvider
switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    # Enrichment stays in the staged scripts, never in the executed replay.
    $this.CurrentState.ReleaseTime = Get-NeverRunReleaseTime
    $this.Print()
    $this.Write()
  }
  'Changed|Updated' { $this.Message() }
  'Updated' { $this.Submit() }
}
'@
    $afterText = @'
$this.CurrentState.Version = Get-NeverRunProvider
$TaskUpdate = Get-DumplingsTaskUpdate -Context $this
if ($TaskUpdate.NeedsMetadata) {
  # Enrichment stays in the staged scripts, never in the executed replay.
  $this.CurrentState.ReleaseTime = Get-NeverRunReleaseTime
}
Complete-DumplingsTaskUpdate -Context $this -Update $TaskUpdate -CurrentState $this.CurrentState
'@
    function Add-StagedFile($Key, $Side, $Source) {
      $path = Join-Path $batch $Side $Key
      $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
      [IO.File]::WriteAllText($path, $Source)
      return $path
    }
  }
  BeforeEach {
    $batch = (New-Item -ItemType Directory -Path (Join-Path $TestDrive ([guid]::NewGuid()))).FullName
    $key = 'Example.One/Secondary.ps1'
    $oldPath = Add-StagedFile $key before $beforeText
    $newPath = Add-StagedFile $key after $afterText
  }
  It 'derives the same masked lifecycle for different verified provider and enrichment bodies' {
    $one = Get-BatchReplayPolicy $oldPath $newPath
    $oldPath = Add-StagedFile $key before ($beforeText.Replace('Get-NeverRun', 'Get-Other'))
    $newPath = Add-StagedFile $key after ($afterText.Replace('Get-NeverRun', 'Get-Other'))
    $two = Get-BatchReplayPolicy $oldPath $newPath
    $two.Before | Should -BeExactly $one.Before
    $two.After | Should -BeExactly $one.After
    $two.Enrich | Should -BeTrue
    ($two.Before + $two.After) | Should -Not -Match 'Get-(?:NeverRun|Other)'
    $two.After | Should -Match '^param\(\$Context\)'
    $two.After | Should -Not -Match '\$this\b'
  }
  It 'rejects <problem> before a cached replay can pass the file' -ForEach @(
    @{ problem = 'provider drift'; side = 'after'; from = 'Get-NeverRunProvider'; to = 'Get-DifferentProvider' }
    @{ problem = 'enrichment drift'; side = 'after'; from = 'Get-NeverRunReleaseTime'; to = 'Get-OtherDate' }
    @{ problem = 'nonstandard status clause'; side = 'before'; from = "'Changed|Updated'"; to = "'Changed'" }
    @{ problem = 'extra write'; side = 'before'; from = '$this.Write()'; to = '$this.Write(); $this.Write()' }
    @{ problem = 'over-broad guard'; side = 'after'; from = '$TaskUpdate.NeedsMetadata'; to = '$TaskUpdate.Accepted' }
    @{ problem = 'missing enriched state'; side = 'after'; from = ' -CurrentState $this.CurrentState'; to = '' }
    @{ problem = 'code after completion'; side = 'after'; from = '-CurrentState $this.CurrentState'; to = '-CurrentState $this.CurrentState; Get-NeverRunProvider' }
    @{ problem = 'unparseable proposed script'; side = 'after'; from = 'if ('; to = 'if ((' }
  ) {
    $text = if ($side -eq 'before') { $beforeText } else { $afterText }
    $null = Add-StagedFile $key $side ($text.Replace($from, $to))
    { Get-BatchReplayPolicy $oldPath $newPath } | Should -Throw
  }
  It 'classifies enrichment control flow: <flow>' -ForEach @(
    @{ flow = 'foreach ($item in $items) { continue }'; local = $true }
    @{ flow = 'switch ($value) { default { break } }'; local = $true }
    @{ flow = 'if ($skip) { continue }'; local = $false }
    @{ flow = 'if ($skip) { break }'; local = $false }
    @{ flow = 'foreach ($item in $items) { return }'; local = $false }
    @{ flow = ':outer while ($more) { break outer }'; local = $false }
    @{ flow = 'foreach ($item in $items) { $items.Where({ continue }) }'; local = $false }
  ) {
    $original = '$this.CurrentState.ReleaseTime = Get-NeverRunReleaseTime'
    $oldPath = Add-StagedFile $key before ($beforeText.Replace($original, $flow))
    $newPath = Add-StagedFile $key after ($afterText.Replace($original, $flow))
    if ($local) { (Get-BatchReplayPolicy $oldPath $newPath).Enrich | Should -BeTrue }
    else { { Get-BatchReplayPolicy $oldPath $newPath } | Should -Throw '*control transfer*' }
  }
  It 'requires the entire enrichment body to remain verbatim for <kind>' -ForEach @(
    @{ kind = 'single quotes'; literal = "'first`n    second'" }
    @{ kind = 'double quotes'; literal = '"first' + "`n" + '    $second"' }
    @{ kind = 'literal here-string'; literal = "@'`nfirst`n    second`n'@" }
    @{ kind = 'expandable here-string'; literal = '@"' + "`n" + 'first' + "`n" + '    $second' + "`n" + '"@' }
  ) {
    $body = ($literal + "`n    # last line  ").ReplaceLineEndings("`r`n")
    $old = $beforeText.ReplaceLineEndings("`r`n").Replace('Get-NeverRunReleaseTime', $body)
    $new = $afterText.ReplaceLineEndings("`r`n").Replace('Get-NeverRunReleaseTime', $body).
    Replace('  # Enrichment', "`r`n    # Enrichment").Replace('  $this.CurrentState.ReleaseTime', '    $this.CurrentState.ReleaseTime').
    Replace("# last line  `r`n}", "# last line  `r`n `t`r`n}")
    $oldPath = Add-StagedFile $key before $old
    $newPath = Add-StagedFile $key after $new
    (Get-BatchReplayPolicy $oldPath $newPath).Enrich | Should -BeTrue
    foreach ($changed in @(
        $new.Replace('    # Enrichment', '  # Enrichment')
        $new.Replace('    $this.CurrentState.ReleaseTime', '  $this.CurrentState.ReleaseTime')
        $new.Replace('first' + "`r`n" + '    ', 'first' + "`r`n" + '  ')
        $new.Replace('first' + "`r`n", 'first' + "`n")
        $new.Replace('# last line  ', '# last line')
      )) {
      $newPath = Add-StagedFile $key after $changed
      { Get-BatchReplayPolicy $oldPath $newPath } | Should -Throw '*verbatim*'
    }
  }
  It 'does not enable verbatim enrichment for a multiline string in discovery alone' {
    $discovery = "'first`nsecond'"
    $oldPath = Add-StagedFile $key before ($beforeText.Replace('Get-NeverRunProvider', $discovery))
    $new = $afterText.Replace('Get-NeverRunProvider', $discovery)
    $newPath = Add-StagedFile $key after $new
    (Get-BatchReplayPolicy $oldPath $newPath).Enrich | Should -BeTrue
    $newPath = Add-StagedFile $key after ($new.Replace('  $this.CurrentState.ReleaseTime', '    $this.CurrentState.ReleaseTime'))
    { Get-BatchReplayPolicy $oldPath $newPath } | Should -Throw '*dedent*'
  }
  It 'writes a sorted mixed batch result, including both orphan sides and a bad peer' {
    $null = Add-StagedFile 'Other.Package/Script.ps1' before $beforeText
    $recorded = $afterText.Replace('Get-DumplingsTaskUpdate -Context $this', 'Get-DumplingsTaskUpdate -Context $this -RecordCheck')
    $null = Add-StagedFile 'Other.Package/Script.ps1' after $recorded
    $null = Add-StagedFile 'Changed.Package/Script.ps1' before $beforeText
    $null = Add-StagedFile 'Changed.Package/Script.ps1' after ($afterText.Replace('Get-NeverRunReleaseTime', 'Get-Changed'))
    $null = Add-StagedFile 'Missing.After/Script.ps1' before $beforeText
    $null = Add-StagedFile 'Missing.Before/Script.ps1' after $afterText

    # Isolate the CLI's Pester capture from the Pester process testing the CLI.
    $output = & pwsh -NoProfile -Command {
      param($Runner, $Dir)
      $map = & $Runner -InputDirectory $Dir -WarningAction SilentlyContinue
      ConvertTo-Json -InputObject $map -Compress
    } -args "$PSScriptRoot/Compare-Batch.ps1", $batch
    $LASTEXITCODE | Should -Be 0
    $map = Get-Content -Raw "$batch/results.json" | ConvertFrom-Json -AsHashtable
    ($map.Keys -join ';') | Should -BeExactly "Changed.Package/Script.ps1;$key;Missing.After/Script.ps1;Missing.Before/Script.ps1;Other.Package/Script.ps1"
    $map[$key] | Should -BeTrue
    $map['Other.Package/Script.ps1'] | Should -BeTrue
    $map['Changed.Package/Script.ps1'] | Should -BeFalse
    $map['Missing.After/Script.ps1'] | Should -BeFalse
    $map['Missing.Before/Script.ps1'] | Should -BeFalse
    $output | Should -BeExactly (ConvertTo-Json -InputObject $map -Compress)
  }

  It 'detects state drift, a common wrong action policy, and lost check logs on enrichment failure' {
    $p = Get-BatchReplayPolicy $oldPath $newPath
    $output = & pwsh -NoProfile -Command {
      param($Capture, $Before, $After)
      $mutants = @(
        @{ Id = 1; Enrich = $true; Before = $Before; After = $After.Replace('Invoke-FixtureEnrichment $Context', 'Invoke-FixtureEnrichment $Context; $Context.CurrentState.Locale[0].Value = "different"') }
        @{ Id = 2; Enrich = $true; Before = $Before.Replace('switch -Regex', 'switch -Exact'); After = $After }
        # Both successful runs agree. Only the required-enrichment failure distinguishes detached
        # behavior from the recorded-check contract requested by this mutant policy.
        @{ Id = 3; Enrich = $true; RecordCheck = $true; Before = $Before; After = $After }
      )
      $config = New-PesterConfiguration
      $config.Run.Container = New-PesterContainer -Path $Capture -Data @{ Policies = $mutants }
      $config.Run.PassThru = $true
      $config.TestResult.Enabled = $false
      $config.Output.Verbosity = 'None'
      $run = Invoke-Pester -Configuration $config
      foreach ($test in $run.Tests) { "$($test.Result): $($test.ErrorRecord)" }
    } -args "$PSScriptRoot/Compare-Replay.ps1", $p.Before, $p.After
    $LASTEXITCODE | Should -Be 0
    $output.Count | Should -Be 3
    $output[0] | Should -Match 'Failed: .*before/after mismatch'
    $output[1] | Should -Match 'Failed: .*unexpected status'
    $output[2] | Should -Match 'Failed: .*check logs before required enrichment failed'
  }
}
