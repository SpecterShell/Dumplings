#Requires -Version 7.4
# SPDX-License-Identifier: GPL-3.0-or-later
[CmdletBinding()]
param (
  [string]$Evidence,
  [string]$CasePattern = '*',
  [ValidateRange(1, 10)][int]$Throttle = 6,
  [ValidateRange(10, 600)][int]$CaseTimeout = 160,
  [ValidateRange(30, 7200)][int]$BudgetSeconds = 850
)

$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../../..')).Path
. (Join-Path $Repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
if (!$Evidence) { $Evidence = Join-Path $Repo 'Sandbox/Evidence/nsis-outdir-fix' }
$Evidence = (Resolve-Path -LiteralPath $Evidence).Path
$Plan = Join-Path $Evidence 'plan.json'
if (!(Test-Path -LiteralPath $Plan -PathType Leaf)) {
  $Cache = Join-Path (Get-DumplingsTestFixtureRoot) 'Installers/NSIS'
  $Scoped = 'DBeaver.DBeaver.Community', 'Tencent.WorkBuddy', 'HaiYing.AionUi', 'TK-Copilot.TK-Copilot',
  'AgilentTechnologies.TranslatorX', 'MathiasSvensson.MultiCommander'
  $Cases = @(foreach ($File in Get-ChildItem -LiteralPath $Cache -Recurse -File -Filter '*.exe') {
      $Relative = [IO.Path]::GetRelativePath($Cache, $File.FullName)
      $Package = $Relative.Split([IO.Path]::DirectorySeparatorChar)[0]
      $Sidecar = if (Test-Path -LiteralPath "$($File.FullName).fixture.json") {
        (Get-Content -LiteralPath "$($File.FullName).fixture.json" -Raw | ConvertFrom-Json).Sha256
      }
      $CasesForFile = [ordered]@{ open = @{} }
      if ($Package -cin $Scoped) {
        $Arch = if ($File.Name -match '(?:x86[_-]64|x64|win64)') { 'x64' }
        elseif ($File.Name -match '(?:x86|win32)') { 'x86' } else { 'x64' }
        foreach ($Scope in 'user', 'machine') {
          $Options = @{ Architecture = $Arch; Scope = $Scope }
          if ($Package -ceq 'MathiasSvensson.MultiCommander') {
            $InstallMode = $Scope -eq 'user' ? 'User' : 'All'
            $Options.CommandLine = '"' + $File.FullName + '" /S /InstallMode=' + $InstallMode
          }
          $CasesForFile["$Arch-$Scope"] = $Options
        }
      }
      if ($Package -ceq 'CometNetwork.BitComet') {
        $CasesForFile['x86'] = @{ Architecture = 'x86' }
        $CasesForFile['x64'] = @{ Architecture = 'x64' }
      }
      if ($File.Name -ceq '115br_v36.0.1.exe') { $CasesForFile['x86'] = @{ Architecture = 'x86' } }
      if ($Package -ceq 'Youzini-afk.Varin') {
        $Arch = if ($File.Name -match 'arm64') { 'arm64' } else { 'x64' }
        foreach ($Scope in 'user', 'machine') { $CasesForFile["$Arch-$Scope"] = @{ Architecture = $Arch; Scope = $Scope } }
      }
      if ($File.Name -ceq 'TencentMeeting_0300000000_3.44.10.457_x86_64.publish.exe') {
        $CasesForFile['x64-fresh'] = @{ Architecture = 'x64'; FileSystem = @{}; FileSystemComplete = $true }
      }
      if ($Package -cin 'Yuanfudao.Yuanfudao', 'vivo.OfficeKit', 'Synology.BeeDrive' -or
        ($Package -ceq 'OpenLess.OpenLess' -and $File.Name -match 'x64')) {
        $CasesForFile['x64-machine'] = @{ Architecture = 'x64'; Scope = 'machine' }
      }
      foreach ($Name in $CasesForFile.Keys) {
        # Start the proven stress case, biggest archives, and a real localized/architecture mix early.
        $Priority = if ($Name -eq 'x64-fresh') { 0 }
        elseif ($Name -eq 'open' -and $File.Length -ge 300MB) { 1 }
        elseif ($Name -ne 'open' -or $Package -cin 'Tencent.TencentVideo', 'SejinChun.Imagine', '115.115Chrome') { 2 }
        else { 3 }
        [pscustomobject]@{
          Id = $File.Directory.Name + '-' + $File.BaseName + '-' + $Name
          Package = $Package; RelativePath = $Relative; Path = $File.FullName
          Bytes = $File.Length; CachedSha256 = $Sidecar; Scenario = $Name
          Options = $CasesForFile[$Name]; Priority = $Priority
        }
      }
    })
  if (@($Cases.Id | Sort-Object -Unique).Count -ne $Cases.Count) { throw 'Non-unique corpus case IDs.' }
  $Cases = @($Cases | Sort-Object Priority, @{ Expression = 'Bytes'; Descending = $true }, Id)
  ConvertTo-Json -InputObject $Cases -Depth 10 | Set-Content -LiteralPath $Plan
}

$Cases = @(Get-Content -LiteralPath $Plan -Raw | ConvertFrom-Json -AsHashtable | Where-Object Id -Like $CasePattern)
$Stock = (Get-Content -LiteralPath (Join-Path $Evidence 'stock.json') -Raw | ConvertFrom-Json).StockStage
$Candidate = (Get-Content -LiteralPath (Join-Path $Evidence 'candidate.json') -Raw | ConvertFrom-Json).CandidateStage
$Worker = Join-Path $PSScriptRoot 'Invoke-CorpusSample.ps1'
$Deadline = [DateTime]::UtcNow.AddSeconds($BudgetSeconds)
$Runs = Join-Path $Evidence 'cases'
$null = [IO.Directory]::CreateDirectory($Runs)

$Cases | ForEach-Object -Parallel {
  $Case = $_
  $Deadline = $using:Deadline
  $Directory = Join-Path $using:Runs $Case.Id
  if ([DateTime]::UtcNow -ge $Deadline) { return }
  $null = [IO.Directory]::CreateDirectory($Directory)
  $InputPath = Join-Path $Directory 'input.json'
  $Existing = if (Test-Path -LiteralPath $InputPath -PathType Leaf) {
    Get-Content -LiteralPath $InputPath -Raw | ConvertFrom-Json -AsHashtable
  }
  if (!$Existing) {
    $Hash = (Get-FileHash -LiteralPath $Case.Path).Hash
    $Case['ObservedSha256'] = $Hash
    $Case | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $InputPath
    if ($Case.CachedSha256 -and $Hash -cne $Case.CachedSha256) {
      "Hash mismatch: $($Case.Id)"
      return
    }
  } elseif ($Case.CachedSha256 -and $Existing.ObservedSha256 -cne $Case.CachedSha256) { return }
  foreach ($Variant in 'before', 'after') {
    $StatusPath = Join-Path $Directory "$Variant.status.json"
    if ((Test-Path -LiteralPath $StatusPath) -or [DateTime]::UtcNow -ge $Deadline) { continue }
    $Stage = $Variant -eq 'before' ? $using:Stock : $using:Candidate
    $Start = [Diagnostics.ProcessStartInfo]::new((Join-Path $PSHOME 'pwsh.exe'))
    $Start.UseShellExecute = $false
    $Start.CreateNoWindow = $true
    $Start.RedirectStandardError = $Start.RedirectStandardOutput = $true
    $OutputPath = Join-Path $Directory "$Variant.json.gz"
    foreach ($Argument in '-NoProfile', '-NonInteractive', '-File', $using:Worker, '-Stage', $Stage, '-InputPath', $InputPath, '-OutputPath', $OutputPath) {
      $Start.ArgumentList.Add($Argument)
    }
    $Clock = [Diagnostics.Stopwatch]::StartNew()
    $Process = [Diagnostics.Process]::Start($Start)
    $StandardError = $Process.StandardError.ReadToEndAsync()
    $StandardOutput = $Process.StandardOutput.ReadToEndAsync()
    $Limit = [Math]::Min($using:CaseTimeout, [Math]::Max(1, [int]([DateTime]::UtcNow - $Deadline).Negate().TotalSeconds))
    try {
      $Status = if (!$Process.WaitForExit(1000 * $Limit)) {
        $Process.Kill($true); $Process.WaitForExit()
        'Timeout'
      } elseif ($Process.ExitCode -eq 0 -and (Test-Path -LiteralPath $OutputPath -PathType Leaf)) { 'OK' } else { 'Error' }
      $ErrorText = $StandardError.GetAwaiter().GetResult()
      if ($ErrorText.Length -gt 3000) { $ErrorText = $ErrorText.Substring(0, 3000) }
      [ordered]@{ Id = $Case.Id; Variant = $Variant; Status = $Status; Seconds = $Clock.Elapsed.TotalSeconds; Error = $ErrorText } |
        ConvertTo-Json -Compress | Set-Content -LiteralPath $StatusPath
        "$Variant $Status $($Case.Id)"
      } finally { $Process.Dispose() }
      $null = $StandardOutput.GetAwaiter().GetResult()
    }
  } -ThrottleLimit $Throttle
