#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Destination)

$text = [IO.File]::ReadAllText($Source)
$newline = $text.Contains("`r`n") ? "`r`n" : "`n"
$start = $text.IndexOf('function Expand-Install4jLzmaArchiveEntry {', [StringComparison]::Ordinal)
$end = $text.IndexOf('function Get-Install4jEmbeddedFilesFromText {', [StringComparison]::Ordinal)
if ($start -lt 0 -or $end -le $start) { throw 'Cannot locate the stock LZMA payload handler.' }
$function = $text.Substring($start, $end - $start)
$oldPath = '  $DecodedArchivePath = New-TempFile'
if ($function.IndexOf($oldPath) -lt 0) { throw 'The stock spool allocation changed.' }
$function = $function.Replace($oldPath, '  $DecodedArchivePath = [Install4jSpoolAudit]::Archive')
$begin = $function.IndexOf('    $DecodedStream = [System.IO.File]::Open($DecodedArchivePath,', [StringComparison]::Ordinal)
$finish = $function.IndexOf('    # Materialize only the decoded archive', [StringComparison]::Ordinal)
if ($begin -lt 0 -or $finish -le $begin) { throw 'Cannot locate the stock decode-to-file block.' }
$stockBlock = $function.Substring($begin, $finish - $begin)
$decodeLine = ($stockBlock -split '\r?\n' | Where-Object { $_.TrimStart().StartsWith('$null = Expand-InstallerCompressedStream ') })
if (@($decodeLine).Count -ne 1) { throw 'Cannot reuse the exact stock decoder call.' }
$sharedBlock = @'
    try {
      if ($Path -cne [Install4jSpoolAudit]::Fixture -or $Entry.Offset -ne [Install4jSpoolAudit]::Offset -or
          $Entry.Length -ne [Install4jSpoolAudit]::CompressedBytes -or $DeclaredSize -ne [Install4jSpoolAudit]::DecodedBytes) {
        throw 'The requested archive is outside this benchmark batch.'
      }
      [Threading.Monitor]::Enter([Install4jSpoolAudit]::Gate)
      try {
        if (![IO.File]::Exists($DecodedArchivePath)) {
          $partial = "$DecodedArchivePath.building"
          try {
            $DecodedStream = [IO.File]::Open($partial, 'CreateNew', 'Write', 'Read')
            try {
__STOCK_DECODE__
              if ($DecodedStream.Length -ne $DeclaredSize) { throw 'Unexpected spool length.' }
            } finally { $DecodedStream.Dispose() }
            [IO.File]::Move($partial, $DecodedArchivePath)
            [Install4jSpoolAudit]::Builds++
          } finally {
            if ([IO.File]::Exists($partial)) { [IO.File]::Delete($partial) }
          }
        }
      } finally { [Threading.Monitor]::Exit([Install4jSpoolAudit]::Gate) }
    } finally { $CompressedRange.Dispose() }

'@
$sharedBlock = ($sharedBlock.Replace('__STOCK_DECODE__', ('              ' + $decodeLine.TrimStart())) -replace '\r?\n', $newline) + $newline
$function = $function.Substring(0, $begin) + $sharedBlock + $function.Substring($finish)
$delete = '    Remove-Item -Path $DecodedArchivePath -Force -ErrorAction SilentlyContinue'
if ($function.IndexOf($delete) -lt 0) { throw 'The stock spool cleanup changed.' }
$function = $function.Replace($delete, '    # The benchmark batch owns the shared read-only spool.')
[IO.File]::WriteAllText($Destination, $text.Substring(0, $start) + $function + $text.Substring($end), [Text.UTF8Encoding]::new($false))
