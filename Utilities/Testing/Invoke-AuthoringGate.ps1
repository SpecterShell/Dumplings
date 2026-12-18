#Requires -Version 7.6
<#
.SYNOPSIS
  Single mandatory pre-completion authoring gate for WinGet manifests and Dumplings tasks.
.DESCRIPTION
  Runs all deterministic offline and local validation checks in one command and reports
  a structured verdict (or JSON via -AsJson) without stopping on the first failure:
    1. ManifestValidation   - Dumplings WinGetManifest.ps1 validate (Test-WinGetManifest)
    2. AuthoringCompliance  - Utilities/Testing/Test-AuthoringCompliance.ps1 (YAML + AST + cross-file parity)
    3. ScriptAnalyzer       - Invoke-ScriptAnalyzer with Utilities/Testing/PSScriptAnalyzerSettings.psd1
    4. TaskDryRun           - Core/Index.ps1 -Force -Dry -EnableWrite $false -EnableMessage $false -EnableSubmit $false
    5. VmState              - Optional Hyper-V VM Off verification (-CheckVmOff)
  Exits 0 only when every executed check passes; exits 1 otherwise.
.PARAMETER ManifestPath
  Leaf WinGet package-version manifest directory containing *.yaml files.
.PARAMETER TaskName
  Dumplings task name under Tasks/<TaskName> (for example, Contoso.App).
.PARAMETER TaskPath
  Explicit path to a Dumplings task directory or Script.ps1 file.
.PARAMETER SkipDryRun
  Skip executing Core/Index.ps1 -Dry (useful for pure offline checks).
.PARAMETER CheckVmOff
  Verify that the local Hyper-V validation VM is turned Off before completion.
.PARAMETER VmName
  Hyper-V VM name checked when -CheckVmOff is set. Defaults to 'Windows 11'.
.PARAMETER ErrorOnWarning
  Treat WinGet manifest validation warnings as failures.
.PARAMETER PassThru
  Return the structured verdict object.
.PARAMETER AsJson
  Output the structured verdict as JSON.
.EXAMPLE
  .\Utilities\Testing\Invoke-AuthoringGate.ps1 -ManifestPath C:\winget-pkgs\manifests\c\Contoso\App\1.0.0 -TaskName Contoso.App -CheckVmOff
#>
[CmdletBinding()]
param (
  [string]$ManifestPath,
  [string]$TaskName,
  [string]$TaskPath,
  [switch]$SkipDryRun,
  [switch]$CheckVmOff,
  [string]$VmName = 'Windows 11',
  [switch]$ErrorOnWarning,
  [switch]$PassThru,
  [switch]$AsJson
)

Set-StrictMode -Version 3
$ErrorActionPreference = 'Stop'

$RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$ComplianceScript = Join-Path $PSScriptRoot 'Test-AuthoringCompliance.ps1'
$PssaSettings = Join-Path $PSScriptRoot 'PSScriptAnalyzerSettings.psd1'
$WinGetManifestCli = Join-Path $RepoRoot 'Modules\Dumplings.Plugins\Utilities\WinGetManifest.ps1'
$CoreIndexScript = Join-Path $RepoRoot 'Core\Index.ps1'
$PresetPath = Join-Path $RepoRoot 'Preset.yaml'

$ResolvedManifestPath = if (-not [string]::IsNullOrWhiteSpace($ManifestPath)) { [IO.Path]::GetFullPath($ManifestPath) } else { $null }
$ResolvedTaskName = $TaskName
$ResolvedTaskPath = $null
$ResolvedTaskScriptPath = $null

if (-not [string]::IsNullOrWhiteSpace($TaskPath)) {
  $FullTask = [IO.Path]::GetFullPath($TaskPath)
  if (Test-Path -LiteralPath $FullTask -PathType Container) {
    $ResolvedTaskPath = $FullTask
    $ResolvedTaskScriptPath = Join-Path $FullTask 'Script.ps1'
    if ([string]::IsNullOrWhiteSpace($ResolvedTaskName)) {
      $ResolvedTaskName = [IO.Path]::GetFileName($FullTask)
    }
  } else {
    $ResolvedTaskScriptPath = $FullTask
    $ResolvedTaskPath = [IO.Path]::GetDirectoryName($FullTask)
    if ([string]::IsNullOrWhiteSpace($ResolvedTaskName)) {
      $ResolvedTaskName = [IO.Path]::GetFileName($ResolvedTaskPath)
    }
  }
} elseif (-not [string]::IsNullOrWhiteSpace($TaskName)) {
  $ResolvedTaskPath = Join-Path $RepoRoot (Join-Path 'Tasks' $TaskName)
  $ResolvedTaskScriptPath = Join-Path $ResolvedTaskPath 'Script.ps1'
}

if ($null -eq $ResolvedManifestPath -and $null -eq $ResolvedTaskPath -and -not $CheckVmOff) {
  throw 'Specify at least one of -ManifestPath, -TaskName, -TaskPath, or -CheckVmOff.'
}

$Steps = [System.Collections.Generic.List[object]]::new()

function Add-GateStep {
  param (
    [string]$Name,
    [ValidateSet('Passed', 'Failed', 'Skipped')][string]$Status,
    [string]$Message,
    $Details = @()
  )
  $Steps.Add([pscustomobject]@{
      Name    = $Name
      Status  = $Status
      Message = $Message
      Details = $Details
    })
}

# 1. ManifestValidation (WinGetManifest.ps1 validate)
if ($null -ne $ResolvedManifestPath) {
  if (-not (Test-Path -LiteralPath $ResolvedManifestPath -PathType Container)) {
    Add-GateStep -Name 'ManifestValidation' -Status 'Failed' -Message "Manifest directory not found: '$ResolvedManifestPath'."
  } else {
    try {
      $ValArgs = @{
        Command    = 'validate'
        Path       = $ResolvedManifestPath
        PresetPath = $PresetPath
        PassThru   = $true
      }
      if ($ErrorOnWarning) { $ValArgs.ErrorOnWarning = $true }
      $ValResult = & $WinGetManifestCli @ValArgs
      $WarnCount = if ($ValResult -and $ValResult.PSObject.Properties['Warnings']) { @($ValResult.Warnings).Count } else { 0 }
      Add-GateStep -Name 'ManifestValidation' -Status 'Passed' -Message "WinGet manifest schema and semantic validation passed ($WarnCount warning(s))." -Details @($ValResult.Warnings)
    } catch {
      Add-GateStep -Name 'ManifestValidation' -Status 'Failed' -Message $_.Exception.Message
    }
  }
} else {
  Add-GateStep -Name 'ManifestValidation' -Status 'Skipped' -Message 'No -ManifestPath supplied.'
}

# 2. AuthoringCompliance (Test-AuthoringCompliance.ps1)
if ($null -ne $ResolvedManifestPath -or $null -ne $ResolvedTaskPath) {
  try {
    $CompArgs = @{ PassThru = $true }
    if ($null -ne $ResolvedManifestPath) { $CompArgs.ManifestPath = $ResolvedManifestPath }
    if ($null -ne $ResolvedTaskPath) { $CompArgs.TaskPath = $ResolvedTaskPath }
    $CompResult = & $ComplianceScript @CompArgs
    if ($CompResult.Passed) {
      Add-GateStep -Name 'AuthoringCompliance' -Status 'Passed' -Message 'Authoring compliance passed (0 issues).'
    } else {
      Add-GateStep -Name 'AuthoringCompliance' -Status 'Failed' -Message "Authoring compliance reported $($CompResult.IssueCount) issue(s)." -Details $CompResult.Issues
    }
  } catch {
    Add-GateStep -Name 'AuthoringCompliance' -Status 'Failed' -Message $_.Exception.Message
  }
} else {
  Add-GateStep -Name 'AuthoringCompliance' -Status 'Skipped' -Message 'No manifest or task supplied.'
}

# 3. ScriptAnalyzer
if ($null -ne $ResolvedTaskScriptPath) {
  if (-not (Test-Path -LiteralPath $ResolvedTaskScriptPath -PathType Leaf)) {
    Add-GateStep -Name 'ScriptAnalyzer' -Status 'Failed' -Message "Task script not found: '$ResolvedTaskScriptPath'."
  } elseif (-not (Get-Command -Name Invoke-ScriptAnalyzer -ErrorAction SilentlyContinue)) {
    Add-GateStep -Name 'ScriptAnalyzer' -Status 'Failed' -Message 'PSScriptAnalyzer module is not available in this PowerShell session.'
  } else {
    try {
      $Findings = @(Invoke-ScriptAnalyzer -Path $ResolvedTaskScriptPath -Settings $PssaSettings -ErrorAction Stop)
      if ($Findings.Count -eq 0) {
        Add-GateStep -Name 'ScriptAnalyzer' -Status 'Passed' -Message 'PSScriptAnalyzer reported 0 findings.'
      } else {
        $Formatted = @($Findings | ForEach-Object {
            [pscustomobject]@{
              Line     = $_.Line
              Severity = [string]$_.Severity
              RuleName = $_.RuleName
              Message  = $_.Message
            }
          })
        Add-GateStep -Name 'ScriptAnalyzer' -Status 'Failed' -Message "PSScriptAnalyzer reported $($Findings.Count) finding(s)." -Details $Formatted
      }
    } catch {
      Add-GateStep -Name 'ScriptAnalyzer' -Status 'Failed' -Message $_.Exception.Message
    }
  }
} else {
  Add-GateStep -Name 'ScriptAnalyzer' -Status 'Skipped' -Message 'No task script supplied.'
}

# 4. TaskDryRun
if ($null -ne $ResolvedTaskPath -and -not $SkipDryRun) {
  $TasksRoot = Join-Path $RepoRoot 'Tasks'
  $ExpectedTaskDir = Join-Path $TasksRoot $ResolvedTaskName
  if (-not (Test-Path -LiteralPath $ExpectedTaskDir -PathType Container)) {
    Add-GateStep -Name 'TaskDryRun' -Status 'Skipped' -Message "Task '$ResolvedTaskName' is outside Tasks/; pass -SkipDryRun or place under Tasks/ to run Core/Index.ps1."
  } else {
    try {
      $DryOutput = & pwsh -NoProfile -File $CoreIndexScript -Name $ResolvedTaskName -Force -Dry -ThrottleLimit 1 -EnableWrite $false -EnableMessage $false -EnableSubmit $false 2>&1
      $DryExit = $LASTEXITCODE
      $Tail = @($DryOutput | Select-Object -Last 25 | ForEach-Object { [string]$_ })
      if ($DryExit -eq 0) {
        Add-GateStep -Name 'TaskDryRun' -Status 'Passed' -Message "Core/Index.ps1 dry run succeeded for '$ResolvedTaskName'." -Details $Tail
      } else {
        Add-GateStep -Name 'TaskDryRun' -Status 'Failed' -Message "Core/Index.ps1 dry run exited with code $DryExit for '$ResolvedTaskName'." -Details $Tail
      }
    } catch {
      Add-GateStep -Name 'TaskDryRun' -Status 'Failed' -Message $_.Exception.Message
    }
  }
} else {
  $Reason = if ($SkipDryRun) { 'Skipped by -SkipDryRun.' } else { 'No task supplied.' }
  Add-GateStep -Name 'TaskDryRun' -Status 'Skipped' -Message $Reason
}

# 5. VmState (-CheckVmOff)
if ($CheckVmOff) {
  try {
    Import-Module -Name Hyper-V -ErrorAction Stop
    $Vm = Get-VM -Name $VmName -ErrorAction Stop
    if ([string]$Vm.State -ieq 'Off') {
      Add-GateStep -Name 'VmState' -Status 'Passed' -Message "Hyper-V VM '$VmName' is Off."
    } else {
      Add-GateStep -Name 'VmState' -Status 'Failed' -Message "Hyper-V VM '$VmName' is '$($Vm.State)'; restore clean snapshot and stop the VM before finishing."
    }
  } catch {
    Add-GateStep -Name 'VmState' -Status 'Failed' -Message "Failed to verify Hyper-V VM '$VmName': $($_.Exception.Message)"
  }
} else {
  Add-GateStep -Name 'VmState' -Status 'Skipped' -Message 'Pass -CheckVmOff to verify Hyper-V VM state.'
}

$FailedSteps = @($Steps | Where-Object { $_.Status -ceq 'Failed' })
$Passed = ($FailedSteps.Count -eq 0)
$Verdict = [pscustomobject]@{
  Passed       = $Passed
  ManifestPath = $ResolvedManifestPath
  TaskName     = $ResolvedTaskName
  TaskPath     = $ResolvedTaskScriptPath
  FailedCount  = $FailedSteps.Count
  Steps        = $Steps.ToArray()
}

if ($AsJson) {
  $Verdict | ConvertTo-Json -Depth 8
} elseif ($PassThru) {
  Write-Output -InputObject $Verdict
} else {
  foreach ($Step in $Steps) {
    Write-Output "[$($Step.Status.ToUpperInvariant())] $($Step.Name): $($Step.Message)"
    if ($Step.Status -ceq 'Failed' -and $Step.Details) {
      foreach ($Item in @($Step.Details)) {
        if ($Item -is [pscustomobject] -and $Item.PSObject.Properties['Rule']) {
          Write-Output "  - $($Item.File):$($Item.Line) [$($Item.Scope)/$($Item.Rule)] $($Item.Message)"
        } elseif ($Item -is [pscustomobject] -and $Item.PSObject.Properties['RuleName']) {
          Write-Output "  - Line $($Item.Line) [$($Item.Severity)/$($Item.RuleName)] $($Item.Message)"
        } else {
          Write-Output "  - $Item"
        }
      }
    }
  }
  Write-Output "Authoring gate verdict: $(if ($Passed) { 'PASSED' } else { "FAILED ($($FailedSteps.Count) step(s))" })."
}

if (-not $Passed) { exit 1 }
exit 0
