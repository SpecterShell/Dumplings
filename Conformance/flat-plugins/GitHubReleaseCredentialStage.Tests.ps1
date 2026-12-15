#Requires -Version 7.6
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'FixtureToken', Justification = 'Pester shares BeforeAll variables with It blocks.')]
param()

Describe 'Standalone GitHub Releases credential presets' -Tag Offline {
  BeforeAll {
    $Root = (Get-Item -LiteralPath "$PSScriptRoot/../..").FullName
    $Build = & "$Root/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$TestDrive/assembled" -Plugin Source.GitHubRelease -IncludeCore
    $Stage = Join-Path $TestDrive 'relocated releases'
    [IO.Directory]::Move($Build.FullName, $Stage)
    $null = . "$Stage/Import-Plugins.ps1" -Runtime
    $Presets = Join-Path $PSScriptRoot 'Source.GitHubRelease.Standalone/Presets'
    $FixtureToken = 'fixture-' + [guid]::NewGuid().ToString('N')
    $YamlToken = 'fixture-' + [guid]::NewGuid().ToString('N')
    $SecretFile = Join-Path $TestDrive 'local [credentials].yaml'
    [IO.File]::WriteAllText($SecretFile, "ReleasesToken: '$YamlToken'")
    $FixturePatch = Join-Path $TestDrive 'test-path.patch.yaml'
    [IO.File]::WriteAllText($FixturePatch, @"
- id: local
  config:
    Path: '$($SecretFile.Replace("'", "''"))'
"@)

    function Get-OfflineCatalog([scriptblock]$Send, $SenderState) {
      New-DumplingsTokenCredentialDefinition
      New-GitHubReleaseHttpDefinition -Send $Send -SenderState $SenderState
      New-GitHubReleaseServiceDefinition
    }

    function New-CredentialTestRuntime {
      [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'The offline runtime is owned by the test.')]
      param ($Catalog, [string[]]$PatchPath = @())

      Start-DumplingsPluginRuntime -Plugin @(Read-DumplingsPluginPreset -Path "$Presets/releases.yaml" -PatchPath $PatchPath -Catalog $Catalog)
    }

    function Test-ErrorCanary {
      param ($Record, [string]$Canary)

      $Seen = [Collections.Generic.HashSet[object]]::new([Collections.Generic.ReferenceEqualityComparer]::Instance)
      $Pending = [Collections.Generic.Stack[object]]::new()
      $Pending.Push($Record)
      while ($Pending.Count) {
        $Node = $Pending.Pop()
        if ($null -eq $Node -or !$Seen.Add($Node)) { continue }
        if ($Node.ToString().Contains($Canary, [StringComparison]::Ordinal)) { return $true }
        if ($Node -is [Management.Automation.ErrorRecord]) {
          $Pending.Push($Node.Exception)
          $Pending.Push($Node.ErrorDetails.Message)
          $Pending.Push($Node.TargetObject)
          $Pending.Push($Node.InvocationInfo.PositionMessage)
        } elseif ($Node -is [Exception]) {
          $Pending.Push($Node.InnerException)
          if ($Node -is [AggregateException]) { foreach ($Inner in $Node.InnerExceptions) { $Pending.Push($Inner) } }
          if ($Node -is [Management.Automation.IContainsErrorRecord]) { $Pending.Push($Node.ErrorRecord) }
          foreach ($Value in $Node.Data.Values) { $Pending.Push($Value) }
        }
      }
      return $false
    }
  }

  It 'runs the same real release reader with env, YAML and explicit anonymous credentials' {
    (Get-ChildItem "$Stage/Plugins" -Directory).Name | Sort-Object |
      Should -Be @('Credentials.Token', 'Network.GitHub', 'Network.Http', 'Source.Core', 'Source.GitHubRelease')
    (Get-Command New-DumplingsTokenCredentialDefinition).Module.Path |
      Should -BeExactly (Join-Path $Stage 'Plugins/Credentials.Token/Credentials.Token.psm1')
    (Get-Command New-GitHubReleaseServiceDefinition).Module.Path |
      Should -BeExactly (Join-Path $Stage 'Plugins/Source.GitHubRelease/Source.GitHubRelease.psm1')
    (Get-Command Start-DumplingsPluginRuntime).Module.Path |
      Should -BeExactly (Join-Path $Stage 'Core/Libraries/PluginRuntime.psm1')
    $Release = [pscustomobject]@{ tag_name = 'v2.0.0'; name = 'Offline release'; assets = @(@{ name = 'tool-x64.zip' }) }
    $Calls = [Collections.Generic.List[object]]::new()
    $Tokens = [Collections.Generic.List[securestring]]::new()
    $SenderState = @{
      Calls = $Calls; Tokens = $Tokens; Release = $Release
      ExpectedEnvironment = $FixtureToken; ExpectedYaml = $YamlToken
    }
    $Send = {
      param($Request, $State)
      $Token = $Request['Token']
      $Plain = if ($null -ne $Token) { [Net.NetworkCredential]::new('', $Token).Password }
      $State.Calls.Add([pscustomobject]@{
          Uri = $Request.Uri.AbsoluteUri; Method = $Request.Method; Accept = $Request.Headers.Accept
          Redirects = $Request.MaximumRedirection; Authentication = $Request.Authentication
          HasToken = $Request.ContainsKey('Token')
          IsEnvironment = $Plain -ceq $State.ExpectedEnvironment; IsYaml = $Plain -ceq $State.ExpectedYaml
        })
      if ($null -ne $Token) { $State.Tokens.Add($Token) }
      $State.Release
    }
    $Catalog = @(Get-OfflineCatalog $Send $SenderState)
    $OriginalEnvironment = $env:DUMPLINGS_RELEASE_TOKEN
    $OriginalLegacy = $env:GH_DUMPLINGS_TOKEN
    $Hash = (Get-FileHash -LiteralPath $SecretFile).Hash
    try {
      $env:DUMPLINGS_RELEASE_TOKEN = $FixtureToken
      $env:GH_DUMPLINGS_TOKEN = 'ambient-' + [guid]::NewGuid().ToString('N')
      $ExpectedLegacy = $env:GH_DUMPLINGS_TOKEN
      $Results = @(foreach ($Case in 'environment', 'local', 'anonymous') {
          $Patches = switch ($Case) {
            local { "$Presets/local-yaml.patch.yaml"; $FixturePatch }
            anonymous { "$Presets/anonymous.patch.yaml" }
          }
          $Runtime = New-CredentialTestRuntime $Catalog @($Patches)
          try {
            $Provider = $Runtime.Registry.Resolve('credential.token', $Case)
            $Read = $Runtime.Registry.Resolve('github.release', 'releases')
            $Response = @(& $Read 'Example-Org/Release.Tool' *>&1)
            $Response.Count | Should -Be 1
            [object]::ReferenceEquals($Response[0], $Release) | Should -BeTrue
            $Response[0]
          } finally { $Runtime.Dispose() }
          { $Provider.GetToken() } | Should -Throw '*disposed*'
        })
      ($env:DUMPLINGS_RELEASE_TOKEN -ceq $FixtureToken) | Should -BeTrue
      ($env:GH_DUMPLINGS_TOKEN -ceq $ExpectedLegacy) | Should -BeTrue
    } finally {
      $env:DUMPLINGS_RELEASE_TOKEN = $OriginalEnvironment
      $env:GH_DUMPLINGS_TOKEN = $OriginalLegacy
    }
    $Results.Count | Should -Be 3
    $Calls.Count | Should -Be 3
    foreach ($Call in $Calls) {
      $Call.Uri | Should -BeExactly 'https://api.github.com/repos/Example-Org/Release.Tool/releases/latest'
      $Call.Method | Should -BeExactly 'Get'
      $Call.Accept | Should -BeExactly 'application/vnd.github+json'
      $Call.Redirects | Should -Be 0
    }
    $Calls.Authentication | Should -Be @('Bearer', 'Bearer', 'None')
    $Calls.HasToken | Should -Be @($true, $true, $false)
    $Calls.IsEnvironment | Should -Be @($true, $false, $false)
    $Calls.IsYaml | Should -Be @($false, $true, $false)
    $Tokens.Count | Should -Be 2
    foreach ($Token in $Tokens) { { $Token.Copy() } | Should -Throw '*disposed*' }
    (Get-FileHash -LiteralPath $SecretFile).Hash | Should -BeExactly $Hash
  }

  It 'rejects missing environment secrets without using the legacy fallback or making HTTP calls' {
    $Catalog = @(Get-OfflineCatalog { throw 'Unexpected HTTP.' })
    $OriginalEnvironment = $env:DUMPLINGS_RELEASE_TOKEN
    $OriginalLegacy = $env:GH_DUMPLINGS_TOKEN
    try {
      $env:DUMPLINGS_RELEASE_TOKEN = $null
      $env:GH_DUMPLINGS_TOKEN = $FixtureToken
      { New-CredentialTestRuntime $Catalog } | Should -Throw '*must be a nonempty token string*'
    } finally {
      $env:DUMPLINGS_RELEASE_TOKEN = $OriginalEnvironment
      $env:GH_DUMPLINGS_TOKEN = $OriginalLegacy
    }
  }

  It 'sanitizes malformed credential YAML and rejects a missing key' {
    $Catalog = @(Get-OfflineCatalog { throw 'Unexpected HTTP.' })
    $Path = Join-Path $TestDrive 'broken.yaml'
    $ConfigPatch = Join-Path $TestDrive 'broken-path.patch.yaml'
    [IO.File]::WriteAllText($ConfigPatch, @"
- id: local
  config:
    Path: '$($Path.Replace("'", "''"))'
"@)
    $Patches = @("$Presets/local-yaml.patch.yaml", $ConfigPatch)
    $Canary = 'yaml-canary-' + [guid]::NewGuid().ToString('N')
    foreach ($Yaml in @("ReleasesToken: '$Canary", "ReleasesToken: !!int $Canary",
        "ReleasesToken: fixture`n'$Canary': 1`n'$Canary': 2")) {
      [IO.File]::WriteAllText($Path, $Yaml)
      try { throw 'history sentinel before YAML activation' } catch { $Prior = $_.Exception }
      $Failure = { New-CredentialTestRuntime $Catalog $Patches } | Should -Throw '*could not be read as a single mapping*' -PassThru
      (Test-ErrorCanary $Failure $Canary) | Should -BeFalse -Because 'the public YAML error and exception chain must be sanitized'
      @($global:Error | Where-Object { Test-ErrorCanary $_ $Canary }).Count |
        Should -Be 0 -Because 'no retained caller error may contain the YAML canary'
      @($global:Error | Where-Object { [object]::ReferenceEquals($_.Exception, $Prior) }).Count | Should -BeGreaterThan 0
    }
    [IO.File]::WriteAllText($Path, "WrongKey: '$FixtureToken'")
    { New-CredentialTestRuntime $Catalog $Patches } | Should -Throw '*does not contain the configured key*'
  }

  It 'rejects caller-controlled endpoints and emits a sanitized sender failure' {
    $Calls = [Collections.Generic.List[securestring]]::new()
    $Send = {
      param($Request, $State)
      $State.Calls.Add($Request.Token)
      $Inner = [Exception]::new([Net.NetworkCredential]::new('', $Request.Token).Password)
      throw [InvalidOperationException]::new('Fixture sender failure.', $Inner)
    }
    $Catalog = @(Get-OfflineCatalog $Send @{ Calls = $Calls })
    $Canary = 'sender-canary-' + [guid]::NewGuid().ToString('N')
    $OriginalEnvironment = $env:DUMPLINGS_RELEASE_TOKEN
    try {
      $env:DUMPLINGS_RELEASE_TOKEN = $Canary
      $Runtime = New-CredentialTestRuntime $Catalog
      try {
        $Read = $Runtime.Registry.Resolve('github.release', 'releases')
        { & $Read 'https://example.invalid/owner/repo' } | Should -Throw '*owner/repository*'
        $Http = $Runtime.Registry.Resolve('github.release-http', 'http')
        { & $Http ([uri]'https://api.github.com.example.invalid/repos/o/r/releases/latest') $null } |
          Should -Throw '*official HTTPS latest-release endpoint*'
        $Calls.Count | Should -Be 0
        try { throw 'history sentinel before HTTP sender' } catch { $Prior = $_.Exception }
        $Failure = { & $Read 'owner/repo' } | Should -Throw '*latest-release request failed*' -PassThru
        (Test-ErrorCanary $Failure $Canary) | Should -BeFalse -Because 'the public sender error and exception chain must be sanitized'
        @($global:Error | Where-Object { Test-ErrorCanary $_ $Canary }).Count |
          Should -Be 0 -Because 'no retained caller error may contain the sender canary'
        @($global:Error | Where-Object { [object]::ReferenceEquals($_.Exception, $Prior) }).Count | Should -BeGreaterThan 0
        $Calls.Count | Should -Be 1
        { $Calls[0].Copy() } | Should -Throw '*disposed*'
      } finally { $Runtime.Dispose() }
    } finally { $env:DUMPLINGS_RELEASE_TOKEN = $OriginalEnvironment }
  }

  It 'reuses one sender runspace across successes and failures and closes it at disposal' {
    $Observations = [Collections.Generic.List[object]]::new()
    $Send = {
      param($Request, $State)
      $State.Add(@{ Runspace = [runspace]::DefaultRunspace; RetainedErrors = $global:Error.Count; History = @(Get-History).Count })
      if ($State.Count -eq 3) {
        Write-Error 'Fixture nonterminating sender error.' -ErrorAction Continue
        return @{ tag_name = 'must not escape' }
      }
      if ($State.Count % 2) { throw 'Fixture sender failure.' }
      @{ tag_name = 'v2.0.0' }
    }
    $Catalog = @(Get-OfflineCatalog $Send $Observations)
    $Runtime = New-CredentialTestRuntime $Catalog @("$Presets/anonymous.patch.yaml")
    try {
      $Read = $Runtime.Registry.Resolve('github.release', 'releases')
      try { throw 'history sentinel before repeated requests' } catch { $Prior = $_.Exception }
      foreach ($Pair in 1..3) {
        { & $Read 'owner/repo' } | Should -Throw '*latest-release request failed*'
        (& $Read 'owner/repo').tag_name | Should -BeExactly 'v2.0.0'
      }
      $Observations.Count | Should -Be 6
      $Runspace = $Observations[0].Runspace
      [object]::ReferenceEquals($Runspace, [runspace]::DefaultRunspace) | Should -BeFalse
      foreach ($Observation in $Observations) {
        [object]::ReferenceEquals($Observation.Runspace, $Runspace) | Should -BeTrue
        $Observation.RetainedErrors | Should -Be 0
        $Observation.History | Should -Be 0
      }
      @($global:Error | Where-Object { [object]::ReferenceEquals($_.Exception, $Prior) }).Count | Should -BeGreaterThan 0
    } finally { $Runtime.Dispose() }
    $Runspace.RunspaceStateInfo.State.ToString() | Should -BeExactly 'Closed'
  }

  AfterAll {
    if ($Stage) {
      $stagePrefix = [IO.Path]::GetFullPath($Stage).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
      Get-Module -All | Where-Object { $_.Path -and [IO.Path]::GetFullPath($_.Path).StartsWith($stagePrefix, [StringComparison]::OrdinalIgnoreCase) } |
        Remove-Module -Force -ErrorAction Ignore
    }
  }
}
