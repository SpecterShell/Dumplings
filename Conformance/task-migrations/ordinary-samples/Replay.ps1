#Requires -Version 7.4
[CmdletBinding()]
param(
  [Parameter(Mandatory)][ValidateSet('Before', 'Control', 'Compare')][string]$Phase,
  [ValidateNotNullOrEmpty()][string]$CandidateRoot,
  [ValidateNotNullOrEmpty()][string]$StageRoot
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/../Harness.ps1"
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
if ($StageRoot) {
  if ($Phase -ne 'Compare') { throw '-StageRoot is only valid for Compare.' }
  $StageRoot = (Resolve-Path -LiteralPath $StageRoot).ProviderPath
  $stageLayout = Import-PowerShellDataFile -LiteralPath (Join-Path $StageRoot 'Plugins.psd1')
  if ('Task.Package' -notin $stageLayout.Order -or 'PackageModule' -in $stageLayout.Order -or
    (Test-Path -LiteralPath (Join-Path $StageRoot 'Modules/PackageModule'))) {
    throw 'The stage must provide Task.Package without the PackageModule umbrella.'
  }
}
$sourceRoot = if ($PSBoundParameters.ContainsKey('CandidateRoot')) {
  if ($Phase -ne 'Compare') { throw '-CandidateRoot is only valid for Compare.' }
  (Resolve-Path -LiteralPath $CandidateRoot).ProviderPath
} elseif ($Phase -eq 'Before') { "$PSScriptRoot/legacy" } else { "$root/Tasks" }
$evidence = "$root/Sandbox/Evidence/task-migrations/ordinary-samples"
$baseline = "$evidence/before.json"
if (($Phase -eq 'Before') -eq (Test-Path -LiteralPath $baseline)) {
  throw "Before needs a new baseline; Control and Compare require an existing one: $baseline"
}
$run = (New-Item -ItemType Directory "$evidence/$Phase-$([guid]::NewGuid())").FullName
$scripts = [ordered]@{}
foreach ($package in Get-ChildItem "$PSScriptRoot/legacy" -Directory) {
  $name = $package.Name
  $old = "$package/Script.ps1"
  $source = Join-Path $sourceRoot $name 'Script.ps1'
  $dest = New-Item -ItemType Directory "$run/scripts/$name"
  Copy-Item -LiteralPath $source -Destination $dest
  $configSource = if ($Phase -eq 'Compare') { Join-Path $sourceRoot $name 'Config.yaml' } else { "$package/Config.yaml" }
  Copy-Item -LiteralPath $configSource -Destination $dest
  $scripts[$name] = (Get-FileHash "$dest/Script.ps1").Hash
  $scripts["$name/Config.yaml"] = (Get-FileHash "$dest/Config.yaml").Hash
  $same = $scripts[$name] -ceq (Get-FileHash $old).Hash
  if (($Phase -eq 'Control' -and !$same) -or ($Phase -eq 'Compare' -and $same)) { throw "$Phase : unexpected script identity for $name" }
}
$inputs = [ordered]@{}
foreach ($file in @(Get-ChildItem "$PSScriptRoot/legacy", "$PSScriptRoot/reference" -File -Recurse) + @(Get-Item "$PSScriptRoot/sources.json")) {
  $inputs[[IO.Path]::GetRelativePath($PSScriptRoot, $file.FullName)] = (Get-FileHash $file.FullName).Hash
}
$json = [System.Text.Json.Nodes.JsonNode]
$captureCode = Get-ReplayCaptureFingerprint -Directory $PSScriptRoot -Root $root
$metadata = [ordered]@{
  capture = $run; sourceRoot = $sourceRoot; scripts = $scripts; inputs = $inputs; pwsh = $PSVersionTable.PSVersion.ToString()
  captureCode = $captureCode
}
if ($StageRoot) {
  $metadata['stageRoot'] = $StageRoot
  $metadata['stageLayoutSha256'] = (Get-FileHash -LiteralPath (Join-Path $StageRoot 'Plugins.psd1')).Hash
} else {
  $module = "$root/Modules/Dumplings.Plugins"
  $overrides = [ordered]@{}
  foreach ($path in git -C $module ls-files -mo --exclude-standard -- '*.ps1' '*.psm1' '*.psd1') {
    if ($path -notlike 'Tests/*') { $overrides[$path] = if (Test-Path "$module/$path") { (Get-FileHash "$module/$path").Hash } }
  }
  $metadata['packageModule'] = git -C $module rev-parse HEAD
  $metadata['runtimeOverrides'] = $overrides
}
if ($Phase -ne 'Before') {
  $before = $json::Parse([IO.File]::ReadAllText($baseline))
  Assert-ReplayFixtureIntegrity -Oracle $before -Inputs $inputs -CaptureCode @($captureCode.Keys)
  $metadata['oracleSha256'] = (Get-FileHash -LiteralPath $baseline).Hash
}
$index = $json::Parse(($metadata | ConvertTo-Json -Depth 10))
if (!$StageRoot -and $Phase -ne 'Before' -and (!$json::DeepEquals($before['runtimeOverrides'], $index['runtimeOverrides']) -or
    !$json::DeepEquals($before['packageModule'], $index['packageModule']))) {
  Write-Warning 'PackageModule changed between captures; inspect both runtime fingerprints.'
}
$config = New-PesterConfiguration
$config.Run.Container = New-PesterContainer -Path "$PSScriptRoot/Capture.ps1" -Data @{
  RunPath = $run; UseTaskProvider = $Phase -eq 'Compare'; StageRoot = $StageRoot
}
$config.Run.PassThru = $true
$config.TestResult.Enabled = $false
$config.Output.Verbosity = 'Detailed'
$savedEnvironment = @{}
try {
  if ($StageRoot) {
    # Expected I/O is mocked. Deny an unexpected HTTP fallback and withhold credentials.
    $offline = @{ HTTP_PROXY = 'http://127.0.0.1:1'; HTTPS_PROXY = 'http://127.0.0.1:1'; ALL_PROXY = 'http://127.0.0.1:1'; NO_PROXY = $null }
    foreach ($name in 'DUMPLINGS_SECRET', 'GH_DUMPLINGS_TOKEN', 'GITHUB_TOKEN', 'GH_TOKEN', 'TG_BOT_TOKEN', 'TG_CHAT_ID', 'MT_BOT_TOKEN', 'MT_ROOM_ID') {
      $offline[$name] = $null
    }
    foreach ($entry in $offline.GetEnumerator()) {
      $savedEnvironment[$entry.Key] = [Environment]::GetEnvironmentVariable($entry.Key)
      [Environment]::SetEnvironmentVariable($entry.Key, $entry.Value)
    }
  }
  $result = Invoke-Pester -Configuration $config
} finally {
  foreach ($entry in $savedEnvironment.GetEnumerator()) { [Environment]::SetEnvironmentVariable($entry.Key, $entry.Value) }
}
if ($result.Result -ne 'Passed' -or $result.PassedCount -ne 4) { throw "Incomplete capture: $run" }
$cases = [System.Text.Json.Nodes.JsonObject]::new()
$ledger = [Collections.Generic.List[string]]::new()
foreach ($file in Get-ChildItem "$run/*/*/observed.json") {
  $key = [IO.Path]::GetRelativePath($run, $file.DirectoryName).Replace('\', '/')
  $record = $json::Parse([IO.File]::ReadAllText($file.FullName))
  $cases.Add($key, $record)
  foreach ($item in $record['manifests'].GetEnumerator()) { $ledger.Add("$($item.Value)  $key/$($item.Key.Replace('\','/'))") }
}
if ($cases.Count -ne $result.PassedCount) { throw "Missing case output: $run" }
$ledger.Sort([StringComparer]::Ordinal)
[IO.File]::WriteAllText("$run/manifests.sha256", ($ledger -join "`n") + "`n")
$index['cases'] = $cases
$options = [System.Text.Json.JsonSerializerOptions]::new([System.Text.Json.JsonSerializerOptions]::Default)
$options.WriteIndented = $true
[IO.File]::WriteAllText("$run/index.json", $index.ToJsonString($options))
if ($Phase -eq 'Before') { [IO.File]::Copy("$run/index.json", $baseline) }
elseif (!$json::DeepEquals($before['cases'], $cases)) {
  foreach ($case in $cases.GetEnumerator()) {
    foreach ($field in $case.Value.GetEnumerator()) {
      if (!$json::DeepEquals($before['cases'][$case.Key][$field.Key], $field.Value)) { Write-Warning "$($case.Key): $($field.Key) differs" }
    }
  }
  throw "Raw comparison failed: $run/index.json vs $baseline"
}
Write-Output "$Phase : $($cases.Count) cases, $($ledger.Count) manifests. Evidence: $run/index.json"
