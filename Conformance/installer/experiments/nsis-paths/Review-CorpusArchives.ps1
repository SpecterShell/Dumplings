#Requires -Version 7.4
# SPDX-License-Identifier: MIT
[CmdletBinding()]
param (
  [Parameter(Mandatory)][string]$Evidence,
  [string]$Pattern = '*'
)

$ErrorActionPreference = 'Stop'
$Evidence = (Resolve-Path -LiteralPath $Evidence).Path
$Tool = (Get-Command 7z -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$Compare = Get-Content -LiteralPath (Join-Path $Evidence 'comparison.json') -Raw | ConvertFrom-Json
$Changed = @($Compare.Cases | Where-Object { $_.Id -like $Pattern -and $_.ExtractedFiles })
$Reviews = Join-Path $Evidence 'archive'
$null = [IO.Directory]::CreateDirectory($Reviews)
$Comparer = [StringComparer]::OrdinalIgnoreCase

function Read-ProjectedPath ([string]$Path) {
  $Zip = [IO.Compression.GZipStream]::new([IO.File]::OpenRead($Path), [IO.Compression.CompressionMode]::Decompress)
  try {
    [Text.Json.Nodes.JsonNode]::Parse($Zip)['ExtractedFiles'] | ForEach-Object { $_.GetValue[string]() }
  } finally { $Zip.Dispose() }
}

function Get-StaticMember ([string]$Source) {
  $Start = [Diagnostics.ProcessStartInfo]::new($Tool)
  $Start.UseShellExecute = $false
  $Start.CreateNoWindow = $true
  $Start.RedirectStandardError = $Start.RedirectStandardOutput = $true
  $Start.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
  foreach ($Arg in 'l', '-slt', '-sccUTF-8', '--', $Source) { $Start.ArgumentList.Add($Arg) }
  $Process = [Diagnostics.Process]::Start($Start)
  $Read = $Process.StandardOutput.ReadToEndAsync()
  $Err = $Process.StandardError.ReadToEndAsync()
  try {
    if (!$Process.WaitForExit(20000)) { $Process.Kill($true); $Process.WaitForExit(); return }
    if ($Process.ExitCode) { return }
    $Lines = $Read.GetAwaiter().GetResult() -split '\r?\n'
    $Divider = [Array]::IndexOf($Lines, '----------')
    if ($Divider -lt 0 -or 'Type = Nsis' -cnotin $Lines) { return }
    for ($i = $Divider + 1; $i -lt $Lines.Count; $i++) {
      if ($Lines[$i].StartsWith('Path = ')) { $Lines[$i].Substring(7) }
    }
  } finally { $null = $Err.GetAwaiter().GetResult(); $Process.Dispose() }
}

function Get-SuffixMatch ([string[]]$Paths, [hashtable]$ByLeaf) {
  $SuffixMatches = 0
  $OnlyLeaf = 0
  $Unlisted = [Collections.Generic.HashSet[string]]::new($Comparer)
  foreach ($Path in $Paths) {
    $Path = $Path.Replace('/', '\')
    $Leaf = $Path.Substring($Path.LastIndexOf('\') + 1)
    if (!$ByLeaf.ContainsKey($Leaf)) { $null = $Unlisted.Add($Leaf); continue }
    $Found = $false
    foreach ($Relative in $ByLeaf[$Leaf]) {
      if ($Relative.Contains('\') -and ($Comparer.Equals($Path, $Relative) -or $Path.EndsWith("\$Relative", [StringComparison]::OrdinalIgnoreCase))) {
        $Found = $true
        break
      }
    }
    if ($Found) { $SuffixMatches++ } else { $OnlyLeaf++ }
  }
  @{ DirectorySuffixMatches = $SuffixMatches; OnlyLeafMatches = $OnlyLeaf; UnlistedLeaves = @($Unlisted | Sort-Object) }
}

$Rows = @(foreach ($Case in $Changed) {
    $Folder = Join-Path (Join-Path $Evidence 'cases') $Case.Id
    $InputData = Get-Content -LiteralPath (Join-Path $Folder 'input.json') -Raw | ConvertFrom-Json
    $MembersPath = Join-Path $Reviews ($InputData.ObservedSha256 + '.members.txt')
    if (Test-Path -LiteralPath $MembersPath) { $Members = @(Get-Content -LiteralPath $MembersPath) }
    else {
      $Members = @(Get-StaticMember $InputData.Path)
      [IO.File]::WriteAllLines($MembersPath, [string[]]$Members)
    }
    if (!$Members.Count) { [pscustomobject]@{ Id = $Case.Id; Listed = $false }; continue }
    $ByLeaf = @{}
    foreach ($Member in $Members) {
      $Relative = $Member.Replace('/', '\') -replace '^\$[^\\]+\\', ''
      $Leaf = $Relative.Substring($Relative.LastIndexOf('\') + 1)
      if (!$ByLeaf.ContainsKey($Leaf)) { $ByLeaf[$Leaf] = [Collections.Generic.List[string]]::new() }
      $ByLeaf[$Leaf].Add($Relative)
    }
    $A = [string[]]@(Read-ProjectedPath (Join-Path $Folder 'before.json.gz'))
    $B = [string[]]@(Read-ProjectedPath (Join-Path $Folder 'after.json.gz'))
    $ASet = [Collections.Generic.HashSet[string]]::new($A, [StringComparer]::Ordinal)
    $BSet = [Collections.Generic.HashSet[string]]::new($B, [StringComparer]::Ordinal)
    [pscustomobject]@{
      Id = $Case.Id; Listed = $true; ArchiveMembers = $Members.Count; MemberList = Split-Path -Leaf $MembersPath
      Removed = Get-SuffixMatch -Paths @($ASet | Where-Object { !$BSet.Contains($_) }) -ByLeaf $ByLeaf
      Added   = Get-SuffixMatch -Paths @($BSet | Where-Object { !$ASet.Contains($_) }) -ByLeaf $ByLeaf
    }
  })
ConvertTo-Json -InputObject $Rows -Depth 10 | Set-Content -LiteralPath (Join-Path $Reviews 'review.json')
$Rows
