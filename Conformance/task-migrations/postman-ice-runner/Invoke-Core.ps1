#Requires -Version 7.4
param ([Parameter(Mandatory)][string]$Project)

$ErrorActionPreference = 'Stop'
foreach ($name in 'DUMPLINGS_SECRET', 'GH_DUMPLINGS_TOKEN', 'GITHUB_TOKEN', 'GH_TOKEN', 'TG_BOT_TOKEN', 'TG_CHAT_ID', 'MT_BOT_TOKEN', 'MT_ROOM_ID', 'GITHUB_WORKSPACE', 'NO_PROXY') {
  Remove-Item -LiteralPath "Env:$name" -ErrorAction Ignore
}
$env:HTTP_PROXY = $env:HTTPS_PROXY = $env:ALL_PROXY = 'http://127.0.0.1:1'
foreach ($module in 'powershell-yaml', 'PowerHTML') {
  if (!(Get-Module -Name $module -ListAvailable)) { throw "Offline replay requires $module to be installed." }
}

$env:DUMPLINGS_ICE_REPLAY_ROOT = (Resolve-Path -LiteralPath $Project).ProviderPath
Push-Location -LiteralPath $env:DUMPLINGS_ICE_REPLAY_ROOT
try {
  $names = 'Postman.Postman', 'Postman.Postman.arm64'
  $output = @(& ./Core/Index.ps1 -PresetPath ./Runner.yaml -Name $names -ThrottleLimit 1 -PassThru -Force -EnableSubmit -Dry 2>&1 3>&1 4>&1 5>&1 6>&1)
  $output | Out-File -LiteralPath 'runner.log' -Width 240
  $tasks = @($output | Where-Object { $_.PSObject.Properties['InvocationSucceeded'] })
  if ($tasks.Count -ne $names.Count -or @($tasks | Where-Object { !$_.InvocationSucceeded }).Count) {
    throw "Core did not return two successful task invocations. See $PWD/runner.log"
  }
  $status = Get-Content -LiteralPath 'Outputs/Status/status.json' -Raw | ConvertFrom-Json
  if ($status.stopReason -cne 'Completed' -or $status.summary.succeeded -ne $names.Count) {
    throw "Core status did not record both successful tasks. See $PWD/Outputs/Status/status.json"
  }
} finally { Pop-Location }
