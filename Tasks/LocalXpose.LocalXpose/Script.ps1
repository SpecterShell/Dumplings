param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = 'https://api.localxpose.io/api/v2/downloads/loclx-windows-amd64.zip'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'ETag'
  Method      = 'GET'
  ReadVersion = {
    param($Path)
    $Archive = [System.IO.Compression.ZipFile]::OpenRead($Path)
    try {
      $Entry = @($Archive.Entries | Where-Object { $_.FullName -match 'loclx\.exe$' })[0]
      $Stream = $Entry.Open()
      $Memory = [System.IO.MemoryStream]::new()
      try {
        $Stream.CopyTo($Memory)
        $Content = [System.Text.Encoding]::ASCII.GetString($Memory.ToArray())
        if ($Content -match 'localxpose/client/internal/kernel\.Version=([0-9]+(?:\.[0-9]+)+)') {
          $Matches[1]
        } else {
          throw "Could not find embedded LocalXpose version in '$($Entry.FullName)'."
        }
      } finally {
        $Memory.Dispose()
        $Stream.Dispose()
      }
    } finally {
      $Archive.Dispose()
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
