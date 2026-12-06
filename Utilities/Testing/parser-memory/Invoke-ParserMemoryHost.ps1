#Requires -Version 7.4
[CmdletBinding()]
param (
  [Parameter(Mandatory)][string]$RunDirectory,
  [Parameter(Mandatory)][ValidateSet('Plugin', 'ReusedSession')][string]$Mode,
  [Parameter(Mandatory)][ValidateSet('Natural', 'FullGc')][string]$Policy
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Run = Get-Content -LiteralPath (Join-Path $RunDirectory 'run.json') -Raw | ConvertFrom-Json -AsHashtable
$Modules = Join-Path $RunDirectory 'stage/Modules'
$Families = @($Run.Cases.Family | Select-Object -Unique)
$Session = $null
$Adapters = @{}
Add-Type -LiteralPath (Join-Path $PSScriptRoot 'MemorySampler.cs')

function Invoke-OneParserMemoryCase {
  param ([Collections.IDictionary]$Case)

  $Result = $null
  try {
    $Options = @{}
    if ($Case.Architecture) { $Options.Architecture = $Case.Architecture }
    switch ($Mode) {
      'Plugin' {
        # Call Inspect directly so discovery is not an extra parse on this route.
        $Result = & $Adapters[$Case.Family].Operations.Inspect $Case.Path $Options $null
      }
      'ReusedSession' {
        $Shell = [powershell]::Create()
        try {
          $Shell.Runspace = $Session
          $null = $Shell.AddCommand("$($Case.Family)\Get-$($Case.Family)Info").
          AddParameter('Path', $Case.Path).AddParameters($Options).AddParameter('ErrorAction', 'Stop')
          $Results = $Shell.Invoke()
          if ($Shell.Streams.Error.Count) { throw $Shell.Streams.Error[0] }
          if ($Results.Count -ne 1) { throw "Expected one native result for $($Case.Id); got $($Results.Count)." }
          $Result = $Results[0]
        } finally {
          $Results = $null
          $Shell.Dispose()
        }
      }
    }
    if ($null -eq $Result -or $Result -is [array]) { throw "Expected one result for $($Case.Id) ($Mode)." }
    [pscustomobject]@{
      Root     = [WeakReference]::new($Result)
      # Copy only small scalar evidence; the benchmark must not retain result graphs.
      Identity = [ordered]@{
        InstallerType  = [string]$Result.InstallerType
        DisplayName    = [string]$Result.DisplayName
        DisplayVersion = [string]$Result.DisplayVersion
        ProductCode    = [string]$Result.ProductCode
        Scope          = [string]$Result.Scope
      }
    }
  } finally {
    $Result = $null
  }
}

$Process = [Diagnostics.Process]::GetCurrentProcess()
$Trace = [IO.StreamWriter]::new((Join-Path $RunDirectory "$Mode-$Policy.jsonl"), $false, [Text.UTF8Encoding]::new($false))
$Trace.AutoFlush = $true
try {
  switch ($Mode) {
    'Plugin' {
      foreach ($Family in $Families) {
        $Id = "Installer.$Family.InProcess"
        $Plugin = Import-Module -Name (Join-Path $Modules "$Id/$Id.psd1") -PassThru
        $Factory = $Plugin.PrivateData.DumplingsInstallerPlugin.Factory
        $Adapters[$Family] = & $Plugin.ExportedCommands[$Factory]
      }
    }
    'ReusedSession' {
      $State = [Management.Automation.Runspaces.InitialSessionState]::CreateDefault2()
      $State.ThrowOnRunspaceOpenError = $true
      $Imports = @(
        foreach ($Family in $Families) {
          $Library = Join-Path $Modules "Installer.$Family.InProcess/Libraries"
          foreach ($Name in 'Runtime', 'Binary', 'FileSystem', 'Archive', 'PE', 'InstallerDiagnostics', 'InstallerEvidence') {
            Join-Path $Library "Infrastructure/$Name.psm1"
          }
          Join-Path $Library "Installers/$Family.psm1"
        }
      )
      $State.ImportPSModule([string[]]$Imports)
      $Session = [runspacefactory]::CreateRunspace($State)
      $Session.Open()
    }
  }

  $Sequence = 0
  for ($Pass = 1 - $Run.WarmupPasses; $Pass -le $Run.Passes; $Pass++) {
    foreach ($Case in $Run.Cases) {
      $Sequence++
      $Observation = $null
      $Failure = $null
      $Pre = [Dumplings.Testing.ParserMemory.Sampler]::Snapshot($Process)
      $Started = [Diagnostics.Stopwatch]::GetTimestamp()
      try {
        $Observation = Invoke-OneParserMemoryCase -Case $Case
      } catch {
        $Failure = $_.ToString()
      }
      $Elapsed = [Diagnostics.Stopwatch]::GetElapsedTime($Started).TotalMilliseconds
      $Post = [Dumplings.Testing.ParserMemory.Sampler]::Snapshot($Process)
      $Collected = $null
      if ($Policy -eq 'FullGc') {
        [Dumplings.Testing.ParserMemory.Sampler]::Collect()
        $Collected = [Dumplings.Testing.ParserMemory.Sampler]::Snapshot($Process)
      }
      $Row = [ordered]@{
        Mode = $Mode; Policy = $Policy; HostPid = $PID; Sequence = $Sequence; Pass = $Pass
        Fixture = $Case.Id; Family = $Case.Family; FixtureSha256 = $Case.Sha256; FileBytes = $Case.FileBytes
        Milliseconds = $Elapsed; Pre = $Pre; PostNatural = $Post; PostFullGc = $Collected
        ResultRootAliveAfterFullGc = if ($Collected -and $Observation) { $Observation.Root.IsAlive }
        Identity                   = $Observation.Identity
        Failure                    = $Failure
      }
      $Trace.WriteLine(($Row | ConvertTo-Json -Depth 8 -Compress))
      $Row = $Observation = $null
      if ($Failure) { throw "$Mode/$Policy, pass $Pass, $($Case.Id): $Failure" }
      if ($Run.GcDumpTool -and $Pass -in @(0, $Run.Passes) -and $Case.Id -ceq $Run.Cases[-1].Id) {
        $Checkpoint = Join-Path $RunDirectory "$Mode-$Policy-pass$Pass"
        & {
          $PSNativeCommandUseErrorActionPreference = $false
          & $Run.GcDumpTool collect --process-id $PID --output "$Checkpoint.gcdump" --timeout 60 --verbose *> "$Checkpoint.log"
          if ($LASTEXITCODE -ne 0) { Write-Warning "Managed heap snapshot failed. See $Checkpoint.log." }
        }
      }
    }
  }
} finally {
  if ($Session) { $Session.Dispose() }
  $Trace.Dispose()
  $Process.Dispose()
}
