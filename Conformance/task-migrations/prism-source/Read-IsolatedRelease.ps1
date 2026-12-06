# Runs from the task's normal framework call, but only the child process loads and binds the stage.
param ($Options, $Services, $Scope)

. "$PSScriptRoot/ReleaseObservation.ps1"
$evidence = $Services.Evidence
$Options | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath "$evidence/source-config.json"
& "$PSHOME/pwsh" -NoProfile -NonInteractive -File "$PSScriptRoot/Invoke-StagedRelease.ps1" -StageRoot $Services.StageRoot -Fixture $Services.Fixture -Evidence $evidence
if ($LASTEXITCODE -ne 0) { throw "Isolated GitHub source replay failed: $evidence" }
$proof = Get-Content -LiteralPath "$evidence/source-proof.json" -Raw | ConvertFrom-Json
$observation = Get-PrismReleaseObservation $proof.release.value
$json = [System.Text.Json.Nodes.JsonNode]
if ($proof.pid -eq $PID -or
  !$json::DeepEquals($json::Parse(($observation.types | ConvertTo-Json)), $json::Parse(($proof.release.types | ConvertTo-Json)))) {
  throw 'The staged source must run in a separate process and preserve the fixture types in transit.'
}
$global:ReplayEvents.Add('Release')
$global:ReplayPrismRelease = $proof.release.value
$global:ReplayPrismRelease
