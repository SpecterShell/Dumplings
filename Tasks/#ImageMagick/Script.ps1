$Prefix = 'https://imagemagick.org/archive/binaries/'
$ImageMagickXml = Invoke-RestMethod -Uri "${Prefix}digest.rdf"
Publish-DumplingsTaskExport -Key 'ImageMagickFileList' -Value ([string]$ImageMagickXml.OuterXml)