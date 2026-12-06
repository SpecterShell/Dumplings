param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://panel.flipbuilder.com/client/other/getVersion.php'

# Version
$Context.CurrentState.Version = $Object1.professional.windows.newVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerUrl         = 'https://static.flipbuilder.com/download/flippdf2/Flip_PDF_Plus_Pro_x64.zip'
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "Flip_PDF_Plus_Pro_$($Context.CurrentState.Version)_x64.exe"
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
