#Requires -Version 7.6
[CmdletBinding()]
param(
  [Parameter(Mandatory)][ValidateSet('Before', 'Control', 'Compare')][string]$Phase,
  [switch]$PrismSource,
  [string]$EvidenceRoot,
  [string]$StagedEvidenceRoot,
  [string]$StageRoot
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Harness.ps1"
$root = (Resolve-Path "$PSScriptRoot/../..").Path
$evidence = if ($PrismSource) { Join-Path $root 'Sandbox/Evidence/qyzhg.Prism' } else { Join-Path $root 'Sandbox/Evidence/task-migrations' }
$evidenceParent = Join-Path $root 'Sandbox/Evidence'
if ($EvidenceRoot) {
  if ($StagedEvidenceRoot) { throw 'Specify only one evidence root.' }
  $evidence = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($EvidenceRoot)
  $relative = [IO.Path]::GetRelativePath($evidenceParent, $evidence)
  if ([IO.Path]::IsPathRooted($relative) -or $relative -eq '.' -or $relative.Split([IO.Path]::DirectorySeparatorChar)[0] -eq '..') {
    throw 'EvidenceRoot must be a directory under Sandbox/Evidence.'
  }
}
if ($StagedEvidenceRoot) {
  if (!$PrismSource -or $Phase -eq 'Control' -or (($Phase -eq 'Compare') -ne [bool]$StageRoot)) {
    throw 'Staged replay requires -PrismSource and provides -StageRoot only in Compare.'
  }
  $evidence = (Resolve-Path -LiteralPath $StagedEvidenceRoot).ProviderPath
  if ([IO.Path]::GetRelativePath($evidenceParent, $evidence) -notmatch '^qyzhg\.Prism-staged[\\/]run-[a-f0-9-]+$') {
    throw 'Use Replay-Staged.ps1 to allocate a staged evidence directory.'
  }
  $env:GH_DUMPLINGS_TOKEN = ''
} elseif ($StageRoot) { throw '-StageRoot requires a staged evidence directory.' }
$prismBaseline = Join-Path $PSScriptRoot 'prism-source/baseline'
$baseline = Join-Path $evidence 'before.json'
if ($PrismSource -and $Phase -eq 'Control') { throw 'Use Before or Compare for the Prism source provider replay.' }
if (($Phase -eq 'Before') -eq (Test-Path -LiteralPath $baseline)) {
  throw "Before requires a new baseline; Control and Compare require an existing one: $baseline"
}
$run = (New-Item -ItemType Directory -Path (Join-Path $evidence "$Phase-$([guid]::NewGuid())")).FullName
$inputs = [ordered]@{}
$inputFiles = if ($PrismSource) {
  Get-ChildItem "$PSScriptRoot/reference/manifests/q/qyzhg/Prism" -Recurse -File
  Get-Item "$PSScriptRoot/../task-decisions/ordinary.v1.json", "$prismBaseline/Script.ps1", "$prismBaseline/Config.yaml"
} else {
  Get-ChildItem "$PSScriptRoot/reference/manifests", "$PSScriptRoot/legacy" -Recurse -File
  Get-Item "$PSScriptRoot/../task-decisions/*.v1.json"
}
foreach ($file in $inputFiles) {
  $inputs[[IO.Path]::GetRelativePath($PSScriptRoot, $file.FullName)] = (Get-FileHash -LiteralPath $file.FullName).Hash
}
$additionalCaptureFiles = @(if ($StagedEvidenceRoot) { (Get-Item "$PSScriptRoot/prism-source/*.ps1").FullName })
$captureCode = Get-ReplayCaptureFingerprint -Directory $PSScriptRoot -Root $root -AdditionalFiles $additionalCaptureFiles
$json = [System.Text.Json.Nodes.JsonNode]
if ($Phase -ne 'Before') {
  $old = $json::Parse([IO.File]::ReadAllText($baseline))
  Assert-ReplayFixtureIntegrity -Oracle $old -Inputs $inputs -CaptureCode @($captureCode.Keys)
}
$scripts = [ordered]@{}
$useTaskProvider = $Phase -eq 'Compare'
$names = if ($PrismSource) { @('qyzhg.Prism') } else { 'qyzhg.Prism', 'ABC.PowerExtension' }
foreach ($name in $names) {
  $legacy = if ($PrismSource) { "$prismBaseline/Script.ps1" } else { "$PSScriptRoot/legacy/$name/Script.ps1" }
  $live = "$root/Tasks/$name/Script.ps1"
  $same = (Get-FileHash $legacy).Hash -ceq (Get-FileHash $live).Hash
  if (($Phase -eq 'Control' -and !$same) -or ($Phase -eq 'Compare' -and $same)) {
    throw "$name : Control expects the frozen script; Compare expects a migrated script."
  }
  $source = if ($Phase -eq 'Before') { $legacy } else { $live }
  $dir = New-Item -ItemType Directory "$run/scripts/$name"
  Copy-Item -LiteralPath $source -Destination "$dir/Script.ps1"
  $scripts[$name] = (Get-FileHash "$dir/Script.ps1").Hash
  if ($PrismSource -or $useTaskProvider) {
    $taskConfig = if ($Phase -eq 'Before') { "$prismBaseline/Config.yaml" } else { "$root/Tasks/$name/Config.yaml" }
    Copy-Item -LiteralPath $taskConfig -Destination "$dir/Config.yaml"
    $scripts["$name/Config.yaml"] = (Get-FileHash "$dir/Config.yaml").Hash
  }
}
$config = New-PesterConfiguration
$config.Run.Container = New-PesterContainer -Path "$PSScriptRoot/Capture.ps1" -Data @{
  RunPath = $run; PrismOnly = [bool]$PrismSource; UseTaskProvider = $useTaskProvider
  StagedEvidenceRoot = $StagedEvidenceRoot; StageRoot = $StageRoot
}
$config.Run.PassThru = $true
$config.TestResult.Enabled = $false
$config.Output.Verbosity = 'Detailed'
if ($StagedEvidenceRoot) { $config.TestDrive.Enabled = $false }
$module = Join-Path $root 'Modules/Dumplings.Plugins'
$runtime = [ordered]@{}
foreach ($path in git -C $module ls-files -mo --exclude-standard -- '*.ps1' '*.psm1' '*.psd1') {
  if ($path -like 'Tests/*') { continue }
  $runtime[$path] = if (Test-Path -LiteralPath "$module/$path") { (Get-FileHash -LiteralPath "$module/$path").Hash }
}
$revision = git -C $module rev-parse HEAD
$expectedRecords = if ($PrismSource) { 9 } else { 17 }
$index = [ordered]@{
  inputs = $inputs; scripts = $scripts; capture = $run; captureCode = $captureCode
  pwsh = $PSVersionTable.PSVersion.ToString(); packageModule = $revision; runtimeOverrides = $runtime
}
if ($Phase -ne 'Before') { $index['oracleSha256'] = (Get-FileHash -LiteralPath $baseline).Hash }
$result = Invoke-Pester -Configuration $config
if ($result.Result -ne 'Passed' -or $result.PassedCount -ne ($expectedRecords + [int]($useTaskProvider -and !$StagedEvidenceRoot))) {
  throw "Incomplete replay: $run"
}
if ($StagedEvidenceRoot) { $index['releaseInputSha256'] = (Get-FileHash -LiteralPath "$run/release-input.json").Hash }
if ($StagedEvidenceRoot) {
  $index['pid'] = $PID
  $index['packageReplayUsesBootstrap'] = $true
  $index['packageReplayUsesTaskProvider'] = $useTaskProvider
  $index['stageRoot'] = $StageRoot
  if ($StageRoot) {
    $stageFiles = [ordered]@{}
    foreach ($file in Get-ChildItem -LiteralPath (Join-Path $StageRoot 'Modules') -File -Recurse) {
      $stageFiles[[IO.Path]::GetRelativePath($StageRoot, $file.FullName)] = (Get-FileHash -LiteralPath $file.FullName).Hash
    }
    $index['stageFiles'] = $stageFiles
  }
}
$new = $json::Parse(($index | ConvertTo-Json -Depth 80))
$cases = [System.Text.Json.Nodes.JsonObject]::new()
$checksums = [Collections.Generic.List[string]]::new()
$records = @(Get-ChildItem "$run/*/*/observed.json")
if ($records.Count -ne $expectedRecords) { throw "Missing case output: $run" }
foreach ($file in $records) {
  $key = [IO.Path]::GetRelativePath($run, $file.FullName)
  $cases.Add($key, $json::Parse([IO.File]::ReadAllText($file.FullName)))
  foreach ($manifest in $cases[$key]['manifests'].GetEnumerator()) {
    $path = [IO.Path]::Combine([IO.Path]::GetDirectoryName($key), $manifest.Key).Replace('\', '/')
    $checksums.Add("$($manifest.Value)  $path")
  }
}
$checksums.Sort([StringComparer]::Ordinal)
[IO.File]::WriteAllText("$run/manifests.sha256", ($checksums -join "`n") + "`n")
$new['cases'] = $cases
$options = [System.Text.Json.JsonSerializerOptions]::new([System.Text.Json.JsonSerializerOptions]::Default)
$options.WriteIndented = $true
[IO.File]::WriteAllText("$run/index.json", $new.ToJsonString($options))
if ($Phase -eq 'Before') {
  [IO.File]::Copy("$run/index.json", $baseline)
} else {
  if ($StagedEvidenceRoot) {
    foreach ($field in 'pwsh', 'packageModule', 'runtimeOverrides', 'releaseInputSha256') {
      if (!$json::DeepEquals($old[$field], $new[$field])) { throw "Staged replay input changed: $field" }
    }
  }
  $expected = $old['cases'].DeepClone()
  if ($Phase -eq 'Compare' -and !$PrismSource) {
    $key = 'ABC.PowerExtension\lower-version\observed.json'
    $prior = $expected[$key]
    if ($prior -and $prior['state'] -and $prior['state']['InstallerSignatures']) {
      $variant = 'AC81FEAF978C981F2C5EB2389D105A017E8A69302112690F4B5580F4C9D5B369'
      $unsigned = [ordered]@{ ObservedAt = '2026-01-15T12:00:00Z'; Presence = 'Unsigned'; VerificationStatus = 'NotSigned'; SignatureType = 'None' }
      $signer = @{ SchemaVersion = 1; Variants = @{ $variant = @{ Observation = $unsigned; Baseline = $unsigned } } }
      $initializer = 'Installer signature [Download///AC81FEAF978C]: initializing signer baseline (Unsigned); no previous comparable observation.'
      if (!$json::DeepEquals($prior['state']['InstallerSignatures'], $json::Parse(($signer | ConvertTo-Json -Depth 8))) -or
        $prior['logs'][0].ToString() -cne $initializer) { throw 'Unexpected legacy rejected signer evidence.' }
      $null = $prior['state'].Remove('InstallerSignatures')
      $prior['logs'].RemoveAt(0)
      if (!$json::DeepEquals($prior, $cases[$key])) { throw "Rejected signer delta does not match exactly: $run/$key" }
      Write-Output "Verified $key : only the rejected unsigned signer record and its initializer disappeared."
    }
    $legacyMigrateKey = 'ABC.PowerExtension\migrate-legacy-etag\observed.json'
    if ($expected[$legacyMigrateKey] -and $cases[$legacyMigrateKey]) {
      # Compare seeds v2 InstallerTracking instead of retired legacy ETag on disk; compare logical release fields.
      foreach ($node in $expected[$legacyMigrateKey]['stateOnDisk'], $cases[$legacyMigrateKey]['stateOnDisk']) {
        if ($node -is [System.Text.Json.Nodes.JsonObject]) {
          $null = $node.Remove('ETag')
          $null = $node.Remove('InstallerTracking')
        }
      }
    }
  }
  foreach ($entry in $cases.GetEnumerator()) {
    foreach ($field in $entry.Value.GetEnumerator()) {
      if (!$json::DeepEquals($expected[$entry.Key][$field.Key], $field.Value)) {
        Write-Warning "Mismatch: $($entry.Key): $($field.Key)"
      }
    }
  }
  if (!$json::DeepEquals($expected, $cases)) { throw "Comparison failed: $run/index.json vs $baseline" }
  if ($StagedEvidenceRoot) {
    $beforeRun = $old['capture'].ToString()
    $count = 0
    foreach ($entry in $cases.GetEnumerator()) {
      foreach ($manifest in $entry.Value['manifests'].GetEnumerator()) {
        $relative = Join-Path ([IO.Path]::GetDirectoryName($entry.Key)) $manifest.Key
        $beforeBytes = [IO.File]::ReadAllBytes((Join-Path $beforeRun $relative))
        $afterBytes = [IO.File]::ReadAllBytes((Join-Path $run $relative))
        if (![Linq.Enumerable]::SequenceEqual[byte]($beforeBytes, $afterBytes)) {
          throw "Manifest bytes differ: $relative"
        }
        $count++
      }
    }
    [ordered]@{
      before = "$beforeRun/index.json"; after = "$run/index.json"
      cases = $cases.Count; identicalManifestFiles = $count
      compared = @('releaseValuesAndClrTypes', 'candidateAndReleaseTimeType', 'stateAndOrderedEffects', 'manifestPathsHashesAndBytes')
    } | ConvertTo-Json | Set-Content -LiteralPath "$evidence/parity.json"
  }
}
Write-Output "$Phase : $($records.Count) cases. Evidence: $run/index.json"
