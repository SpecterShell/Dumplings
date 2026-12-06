#Requires -Version 7.4
param([string]$EvidencePath = 'Sandbox/Evidence/custom-history', [string]$BeforePath = 'Sandbox/Evidence/custom-branch-review/before')
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$destination = Join-Path $root $EvidencePath
$rows = @(Get-Content -LiteralPath "$destination/proposals.json" -Raw | ConvertFrom-Json -AsHashtable)
. "$PSScriptRoot/Tools.ps1"
$inventory = @(Get-Content -LiteralPath "$PSScriptRoot/inventory.json" -Raw | ConvertFrom-Json)
if (Compare-Object $inventory @($rows.File)) { throw 'Proposals differ from the owned inventory' }
$representative = Get-HistorySwitch ([IO.File]::ReadAllText("$PSScriptRoot/Policy.ps1"))
$policy = ($representative.Clauses | Select-Object -Skip 1 | ForEach-Object { $_.Item1.Extent.Text + $_.Item2.Extent.Text }) -join "`n"
$policies = @(Get-Content -LiteralPath "$PSScriptRoot/policies.json" -Raw | ConvertFrom-Json -AsHashtable)
foreach ($entry in $policies) {
  $matching = @($rows | Where-Object { (Get-HistorySwitch $_.Before).Clauses[0].Item1.Value -ceq $entry.Pattern })
  if ($matching.Count -ne $entry.Tasks) { throw "Policy count differs: $($entry.Name)" }
}
$coverage = @(foreach ($row in $rows) {
    $frozen = [IO.File]::ReadAllText((Join-Path $BeforePath $row.File))
    if ($frozen -cne $row.Before -or (Convert-HistoryScript $frozen) -cne $row.After) { throw "Frozen source or proposal mismatch: $($row.File)" }
    $switch = Get-HistorySwitch $frozen
    $taskPolicy = ($switch.Clauses | Select-Object -Skip 1 | ForEach-Object { $_.Item1.Extent.Text + $_.Item2.Extent.Text }) -join "`n"
    if ($taskPolicy.ReplaceLineEndings("`n") -cne $policy.ReplaceLineEndings("`n")) { throw "Unrepresented policy: $($row.File)" }
    $live = [IO.File]::ReadAllText((Join-Path "$root/Tasks" $row.File))
    $replay = @(Get-Content -LiteralPath "$destination/batch-$($row.Batch)/replay.json" -Raw | ConvertFrom-Json -AsHashtable)
    $summary = @($replay | Where-Object { $_.File -eq $row.File -and $_.ContainsKey('Comparisons') })
    if ($summary.Count -ne 1 -or $summary[0].Comparisons -ne 93 -or $live -cne $row.After) { throw "Incomplete migration evidence: $($row.File)" }
    $cases = @($replay | Where-Object { $_.File -eq $row.File -and -not $_.ContainsKey('Comparisons') })
    if ($cases.Count -ne 93 -or @($cases | Where-Object { $_.Pass -ne $true }).Count) { throw "Missing recorded cases: $($row.File)" }
    [ordered]@{
      File = $row.File; Batch = $row.Batch; Comparisons = $summary[0].Comparisons
      BeforeSha256 = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($row.Before)))
      AfterSha256  = (Get-FileHash -LiteralPath (Join-Path "$root/Tasks" $row.File)).Hash
    }
  })
if ($coverage.Count -ne 70) { throw 'Coverage is not exactly 70 tasks' }
$report = [ordered]@{
  Cohort = 70; Migrated = $coverage.Count; Batches = 7; Comparisons = [int]($coverage.Comparisons | Measure-Object -Sum).Sum
  CasesPerTask = 93; NormalCases = 6300; InjectedBoundaryCases = 210; Skipped = 0
  DistinctPolicies = 2; StandalonePolicyFixture = 'Conformance/task-migrations/custom-history/policies.json'
  StandaloneReplay  = if (Test-Path -LiteralPath "$destination/standalone.json") { Get-Content -LiteralPath "$destination/standalone.json" -Raw | ConvertFrom-Json -AsHashtable }
  FinalFullReplay   = if (Test-Path -LiteralPath "$destination/full-replay-result.json") { Get-Content -LiteralPath "$destination/full-replay-result.json" -Raw | ConvertFrom-Json -AsHashtable }
  Runtime           = $PSVersionTable.PSVersion.ToString()
  PackageModuleHead = (git -C "$root/Modules/Dumplings.Plugins" rev-parse HEAD)
  RealEffects       = @('comparison', 'print rendering', 'history YAML writes', 'state YAML and symlink writes', 'message rendering', 'FollowLog callback with enabled and disabled transport')
  Intercepted       = @('message queue dispatch', 'console rendering', 'logging output')
  Gaps              = @(
    'Metadata expressions and discovery IO are opaque ordered stand-ins, not live upstream or full-script source replay. Their original clause is byte-identical.'
    'Three injected boundaries per task test metadata failure, history-write failure and an early return. Original switches contain no return statements.'
    'Dry is enabled and submission is forbidden. These provider switches have no Submit call, so no manifests are generated.'
    'Fresh task contexts start with MessageEnabled false, as in the runner. Pre-enabled reused task contexts are outside this replay.'
    'Transport dispatch is intercepted before outbound IO. Actual Telegram delivery and queue-worker behavior are not exercised.'
  )
  Tasks             = $coverage
}
$report | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath "$destination/report.json" -Encoding utf8
$lines = @(
  '# Custom history migration', '',
  'Migrated all 70 five-clause switches in seven verified batches. No module or shared-code edits and no commits.', '',
  '## Coverage', '',
  '70 task tests, 6,510 before/after comparisons, zero skips. Each task covers nine decisions, known and unknown history, four write/message gate combinations plus absent preferences, and three injected failure/return boundaries.', '',
  'The replay uses the real comparison commands, print renderer, YAML writers, state symlinks, message renderer and FollowLog behavior. Outbound dispatch is intercepted. Per-case expected flags and ordering, actual states, rendered messages and writes are in batch-*/replay.json.', '',
  'Standalone Pester uses two synthetic policy cases, with 186 comparisons and no dependency on ignored evidence. Full batch replay requires the frozen before tree and generated proposals. Full vendor sources are retained only in ignored evidence.', '',
  'History is mutated before later membership predicates. Successful enrichment suppresses later notifications. The 66 rollback-enrichment tasks suppress rollback notifications; the four Softland tasks skip rollback enrichment and notify only for unknown rollback history. Both policies are preserved. A forced first observation still runs both New and Updated clauses, including both writes.', '',
  '## Gaps', ''
) + @($report.Gaps | ForEach-Object { $_; '' })
$lines | Set-Content -LiteralPath "$destination/report.md" -Encoding utf8
[pscustomobject]$report | Select-Object Cohort, Migrated, Batches, Comparisons, Skipped
