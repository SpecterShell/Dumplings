param($Context)

$ExportApacheGroovyFolders = Get-DumplingsTaskExport -From '#Apache.Groovy' -Key 'ApacheGroovyFolders'

# Version
$Context.CurrentState.Version = $ExportApacheGroovyFolders.data.text -match '^groovy-4\.[\d\.]+$' -replace '^groovy-([\d\.]+)$', '$1' |
  Sort-Object -Property { [ChunkVersion]$_ } -Bottom 1

$Object2 = Invoke-RestMethod -Uri 'https://groovy.jfrog.io/ui/api/v1/ui/v2/treebrowser' -Method Post -Headers @{ 'X-Requested-With' = 'XMLHttpRequest' } -ContentType 'application/json' -Body @(
  @{
    type        = 'paginatedJunction'
    repoType    = 'local'
    repoKey     = 'dist-release-local'
    path        = "groovy-windows-installer/groovy-$($Context.CurrentState.Version)"
    repoPkgType = 'Generic'
  } | ConvertTo-Json -Compress
)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://groovy.jfrog.io/artifactory/dist-release-local/$($Object2.data.Where({ $_.text.EndsWith('.msi') }, 'First')[0].path)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
