param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://id.infocamere.it/assets/software/Firma4ng_win.zip'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = {
    param($Path)
    $ZipFile = [System.IO.Compression.ZipFile]::OpenRead($Path)
    try {
      $RelativeFilePath = $ZipFile.Entries.Where({ $_.FullName.EndsWith('.exe') }, 'First')[0].FullName.Replace('/', '\')
    } finally {
      $ZipFile.Dispose()
    }
    [regex]::Match($RelativeFilePath, '(\d+(?:\.\d+)+)').Groups[1].Value
  }
}
if ($Result.NeedsMetadata) {
  $ZipFile = [System.IO.Compression.ZipFile]::OpenRead($Result.Artifacts[0].Path)
  try {
    $RelativeFilePath = $ZipFile.Entries.Where({ $_.FullName.EndsWith('.exe') }, 'First')[0].FullName.Replace('/', '\')
  } finally {
    $ZipFile.Dispose()
  }
  $Result.CandidateState.Installer[0]['NestedInstallerFiles'] = @(
    [ordered]@{
      RelativeFilePath = $RelativeFilePath
    }
  )
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
