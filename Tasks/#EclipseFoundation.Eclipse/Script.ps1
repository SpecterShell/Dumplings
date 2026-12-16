$Object1 = Invoke-RestMethod -Uri 'https://download.eclipse.org/technology/epp/downloads/release/release.xml'
$Export_EclipseVersion = $Object1.packages.present.Split('/')[0]
Publish-DumplingsTaskExport -Key 'EclipseVersion' -Value $Export_EclipseVersion