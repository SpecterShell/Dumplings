param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://downloads.eligian.com/piicrawler-cli-windows-signed.zip'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = {
    param($Path)
    $InstallerFileExtracted = Expand-TempArchive -Path $Path -Name 'piicrawler.exe'
    try {
      $InstallerFile2 = Join-Path $InstallerFileExtracted 'piicrawler.exe' -Resolve
      # Read the version statically from the string literals in the .rdata section (YY.MMDD.build)
      # The version is a compile-time constant and is the only string of this shape in the section
      $Section = (Get-PELayout -Path $InstallerFile2).Sections | Where-Object -Property Name -EQ '.rdata'
      $Stream = [System.IO.File]::OpenRead($InstallerFile2)
      try {
        $Stream.Position = $Section.RawOffset
        $Buffer = [byte[]]::new($Section.RawSize)
        $Read = 0
        while ($Read -lt $Buffer.Length) { $Read += $Stream.Read($Buffer, $Read, $Buffer.Length - $Read) }
      } finally {
        $Stream.Dispose()
      }
      $VersionCandidates = @([regex]::Matches([System.Text.Encoding]::ASCII.GetString($Buffer), '(?<![\d.])\d{2}\.\d{4}\.\d{4}(?![\d.])').Value | Sort-Object -Unique)
      if ($VersionCandidates.Count -ne 1) { throw "Failed to extract the version from the installer: $($VersionCandidates.Count) candidates found" }
      $VersionCandidates[0]
    } finally {
      Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
