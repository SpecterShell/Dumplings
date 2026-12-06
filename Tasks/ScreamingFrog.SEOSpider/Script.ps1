param($Context)

# Version
$Context.CurrentState.Version = (Invoke-WebRequest -Uri 'https://download.screamingfrog.co.uk/products/seo-spider/getlatestversion.php').Content.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://download.screamingfrog.co.uk/products/seo-spider/ScreamingFrogSEOSpider-$($Context.CurrentState.Version).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
