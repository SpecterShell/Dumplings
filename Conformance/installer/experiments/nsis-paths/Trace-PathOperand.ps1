#Requires -Version 7.4
# SPDX-License-Identifier: GPL-3.0-or-later
param (
  [Parameter(Mandatory)][string]$Evidence,
  [ValidateSet('before', 'after')][string]$Variant = 'after'
)

$ErrorActionPreference = 'Stop'
$Evidence = (Resolve-Path -LiteralPath $Evidence).Path
$Source = if ($Variant -eq 'after') { (Get-Content -LiteralPath (Join-Path $Evidence 'candidate.json') -Raw | ConvertFrom-Json).CandidateStage }
else { (Get-Content -LiteralPath (Join-Path $Evidence 'stock.json') -Raw | ConvertFrom-Json).StockStage }
$Root = Join-Path $Evidence ('dbeaver-path-probe' + $(if ($Variant -eq 'before') { '-stock' }))
if (Test-Path -LiteralPath $Root) { throw "Choose fresh scratch evidence; already exists: $Root" }
$null = [IO.Directory]::CreateDirectory($Root)
$Stage = Join-Path $Root 'stage'
Copy-Item -LiteralPath $Source -Destination $Stage -Recurse
$Case = Get-ChildItem -LiteralPath (Join-Path $Evidence 'cases') -Directory | Where-Object Name -Like '*dbeaver*x64-machine'
$Simulator = Join-Path $Stage 'Plugins/Installer.NSIS.InProcess/Libraries/Installers/NSISSimulation.psm1'
$Text = [IO.File]::ReadAllText($Simulator)
$Anchor = '  $State.FileSystem[$NormalizedPath] = $Record'
if ($Text.IndexOf($Anchor) -lt 0 -or $Text.IndexOf($Anchor) -ne $Text.LastIndexOf($Anchor)) { throw 'Expected one projected-file anchor.' }
$Hook = @'
  if ($Exists -and !$IsDirectory -and $NormalizedPath.Split([char]92)[-1] -in 'DBeaver','pgp') {
    $CaptureFrames = @(foreach ($CaptureFrame in Get-PSCallStack) {
        $CaptureVariables = $CaptureFrame.GetFrameVariables()
        [ordered]@{
          Function = $CaptureFrame.FunctionName; Line = $CaptureFrame.ScriptLineNumber
          EntryIndex = if ($CaptureVariables.ContainsKey('PathPosition')) { $CaptureVariables['PathPosition'].Value }
          Entry = if ($CaptureVariables.ContainsKey('Entry')) { $CaptureVariables['Entry'].Value }
        }
      })
    [ordered]@{ Path = $NormalizedPath; Frames = $CaptureFrames } | ConvertTo-Json -Depth 12 -Compress |
      Add-Content -LiteralPath $env:DUMPLINGS_NSIS_PATH_OPERAND_LOG
  }
'@
[IO.File]::WriteAllText($Simulator, $Text.Replace($Anchor, $Hook + [char]10 + $Anchor))
$env:DUMPLINGS_NSIS_PATH_OPERAND_LOG = Join-Path $Root 'operand.jsonl'
$Worker = Join-Path $PSScriptRoot 'Invoke-CorpusSample.ps1'
& (Join-Path $PSHOME 'pwsh') -NoProfile -NonInteractive -File $Worker -Stage $Stage -InputPath (Join-Path $Case.FullName 'input.json') -OutputPath (Join-Path $Root "$Variant.json.gz")
if ($LASTEXITCODE) { throw 'The stage-only DBeaver operand trace failed.' }
