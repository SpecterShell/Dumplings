<#
.SYNOPSIS
  Checks a Windows installer on VirusTotal and uploads it when no report exists.

.DESCRIPTION
  Reports the last analysis stats for a file, its engine detections and the GUI permalink.
  When VirusTotal has no report and -NoUpload is not set, the file is uploaded: files up to
  32 MB go to /files directly, larger files first request a dedicated upload URL so the
  public API accepts them.

  Public API keys are limited to 4 lookups and 4 uploads per minute; polling waits 20
  seconds between requests to stay inside that budget.

.PARAMETER Path
  Local installer to check. The SHA-256 is computed from the file.

.PARAMETER Sha256
  Check a hash only, without a local file. Never uploads.

.PARAMETER NoUpload
  Only read an existing report. Use this for files that must not be shared publicly.

.EXAMPLE
  .\vt-scan.ps1 -Path C:\Downloads\VMark_1.0.7_x64-setup.exe
#>
[CmdletBinding(DefaultParameterSetName = 'Path')]
param (
  [Parameter(Mandatory, ParameterSetName = 'Path')][string]$Path,
  [Parameter(Mandatory, ParameterSetName = 'Hash')][string]$Sha256,
  [switch]$NoUpload,
  [int]$TimeoutSeconds = 1200
)

$ErrorActionPreference = 'Stop'
$api = 'https://www.virustotal.com/api/v3'
$headers = @{ 'x-apikey' = $env:DSH_SECRET_VT_API_KEY }
if (-not $headers['x-apikey']) { throw 'DSH_SECRET_VT_API_KEY is not set.' }

function Invoke-Vt {
  param ([string]$Uri, [int]$Retry = 3)
  for ($i = 1; $i -le $Retry; $i++) {
    try {
      return Invoke-RestMethod -Uri $Uri -Headers $headers -TimeoutSec 120
    } catch {
      $code = $_.Exception.Response.StatusCode.value__
      if ($code -eq 404) { return $null }
      if ($code -eq 429 -and $i -lt $Retry) { Start-Sleep -Seconds 30; continue }
      throw
    }
  }
}

# curl keeps the API key out of the process arguments and lets the multipart form be built
# exactly as VirusTotal expects; PowerShell's -Form sends a body the upload endpoint rejects.
function Send-VtFile {
  param ([string]$Uri, [string]$FilePath)
  $headerFile = [System.IO.Path]::GetTempFileName()
  try {
    Set-Content -LiteralPath $headerFile -Value "x-apikey: $($headers['x-apikey'])" -NoNewline
    $responseFile = [System.IO.Path]::GetTempFileName()
    try {
      curl.exe -s -S --max-time 900 -H "@$headerFile" -F "file=@$FilePath" $Uri -o $responseFile
      if ($LASTEXITCODE -ne 0) { throw "curl upload failed with exit code $LASTEXITCODE" }
      Get-Content -LiteralPath $responseFile -Raw | ConvertFrom-Json
    } finally {
      Remove-Item -LiteralPath $responseFile -Force -ErrorAction SilentlyContinue
    }
  } finally {
    Remove-Item -LiteralPath $headerFile -Force -ErrorAction SilentlyContinue
  }
}

if ($PSCmdlet.ParameterSetName -eq 'Path') {
  $file = Get-Item -LiteralPath $Path
  $Sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
  $size = $file.Length
} else {
  $file = $null
  $size = $null
}

$report = Invoke-Vt -Uri "$api/files/$Sha256"
$uploaded = $false

if (-not $report) {
  if (-not $file -or $NoUpload) {
    [pscustomobject]@{ Sha256 = $Sha256; Found = $false; Uploaded = $false; Stats = $null; Detections = @(); Permalink = "https://www.virustotal.com/gui/file/$Sha256" }
    return
  }
  if ($size -gt 32MB) {
    $target = (Invoke-Vt -Uri "$api/files/upload_url").data
  } else {
    $target = "$api/files"
  }
  $response = Send-VtFile -Uri $target -FilePath $file.FullName
  $analysisId = $response.data.id
  $uploaded = $true

  $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
  while ((Get-Date) -lt $deadline) {
    Start-Sleep -Seconds 20
    $analysis = Invoke-Vt -Uri "$api/analyses/$analysisId"
    if (-not $analysis) { continue }
    if ($analysis.data.attributes.status -eq 'completed') { break }
  }
  $report = Invoke-Vt -Uri "$api/files/$Sha256"
  if (-not $report) {
    [pscustomobject]@{ Sha256 = $Sha256; Found = $false; Uploaded = $uploaded; Stats = $null; Detections = @(); Permalink = "https://www.virustotal.com/gui/file/$Sha256" }
    return
  }
}

$attrs = $report.data.attributes
$stats = $attrs.last_analysis_stats
$detections = @()
if ($attrs.last_analysis_results) {
  $detections = $attrs.last_analysis_results.PSObject.Properties |
    Where-Object { $_.Value.category -in 'malicious', 'suspicious' } |
    ForEach-Object { "$($_.Name): $($_.Value.result)" }
}

[pscustomobject]@{
  Sha256       = $Sha256
  Found        = $true
  Uploaded     = $uploaded
  Size         = if ($size) { $size } else { $attrs.size }
  Type         = $attrs.type_description
  Name         = $attrs.meaningful_name
  Malicious    = $stats.malicious
  Suspicious   = $stats.suspicious
  Undetected   = $stats.undetected
  Engines      = ($stats.malicious + $stats.suspicious + $stats.undetected + $stats.harmless)
  Detections   = $detections
  LastAnalysis = $attrs.last_analysis_date
  Permalink    = "https://www.virustotal.com/gui/file/$Sha256"
}
