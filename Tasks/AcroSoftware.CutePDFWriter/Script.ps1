param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.cutepdf.com/Products/CutePDF/writer.asp'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Content, 'Ver\. (\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture           = 'x64'
  InstallerUrl           = Join-Uri 'https://www.cutepdf.com/Products/CutePDF/writer.asp' $Object1.Links.Where({ try { $_.href.EndsWith('.zip') } catch {} }, 'First')[0].href
  AppsAndFeaturesEntries = @(
    [ordered]@{
      DisplayVersion = " $($Context.CurrentState.Version)"
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
