param($Context)

$Prefix = 'https://www.techhit.com/FromAccountCheck/download.html'
$Object1 = Invoke-WebRequest -Uri $Prefix

# scope
$Context.CurrentState.Installer += [ordered]@{
  Scope        = 'user'
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and -not $_.href.Contains('admin') } catch {} }, 'First')[0].href
}

# machine
$Context.CurrentState.Installer += [ordered]@{
  Scope        = 'machine'
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('admin') } catch {} }, 'First')[0].href
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator      = 'ETag'
  LegacyBaseline = @(
    @{
      Scope     = 'user'
      Validator = 'ETag'
      Values    = @($Context.LastState['ETag'])
    }
    @{
      Scope     = 'machine'
      Validator = 'ETag'
      Values    = @($Context.LastState['ETagMachine'])
    }
  )
  ReadVersion    = { param($Path) Read-ProductVersionFromExe -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
