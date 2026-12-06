#Requires -Version 7.4

$families = [ordered]@{
  CrystalDiskInfo  = @{ Versions = '9.9.3', '9.9.4', '9.9.5'; Editions = 'Standard', 'Aoi', 'KureiKei', 'Shizuku' }
  CrystalDiskMark  = @{ Versions = '9.0.0', '9.0.1', '9.0.3'; Editions = 'Standard', 'Aoi', 'Shizuku' }
  CrystalMarkRetro = @{ Versions = '2.0.6', '2.0.7', '2.1.0'; Editions = 'Standard', 'Aoi', 'Shizuku' }
}
$editionLabels = @{ Standard = 'Standard Edition'; Aoi = 'Aoi Edition'; KureiKei = 'Kurei Kei Edition'; Shizuku = 'Shizuku Edition' }
$tasks = [ordered]@{}
foreach ($product in $families.Keys) {
  foreach ($edition in $families[$product].Editions) {
    $name = "CrystalDewWorld.$product"
    if ($edition -cne 'Standard') { $name += ".$($edition)Edition" }
    $tasks[$name] = @{ Product = $product; Edition = $edition; Slug = $product.ToLowerInvariant() }
  }
}

function Get-CrystalFixtureAsset ($Product, $Version, $Edition, $Suffix = '') {
  $tag = $Edition -ceq 'Standard' ? '' : $Edition
  $file = "$Product$($Version.Replace('.', '_'))$tag$Suffix.exe"
  $ending = $Product -ceq 'CrystalMarkRetro' ? '' : '/download'
  @{ Title = "/$Version/$file"; Url = "https://sourceforge.net/projects/$($Product.ToLowerInvariant())/files/$Version/$file$ending" }
}

function Get-CrystalFixtureRss ($Product, $Version, $Phase) {
  $body = foreach ($edition in $families[$Product].Editions) {
    # A broadly matching alternate arrives first. The exact edition asset must win when available.
    $suffixes = if ($Phase -ceq 'UnverifiedAsset') { 'Legacy' } else { 'Legacy', '' }
    foreach ($suffix in $suffixes) {
      $asset = Get-CrystalFixtureAsset $Product $Version $edition $suffix
      $date = if ($suffix -or $edition -ceq 'Standard') { 'Tue, 01 Dec 2026 12:05:00 UT' }
      else { 'Wed, 02 Dec 2026 00:05:00 UT' }
      "<item><title><![CDATA[$($asset.Title)]]></title><link>$($asset.Url)</link><pubDate>$date</pubDate></item>"
    }
  }
  "<fixture kind='rss'>$($body -join '')</fixture>"
}

function Get-CrystalFixtureHistory ($Product, $Language, $Phase) {
  $prior, $pending, $newer = $families[$Product].Versions
  $entries = switch ($Phase) {
    Initial { @{ Version = $prior; Label = 'older' } }
    Backfill {
      @{ Version = $newer; Label = 'new' }
      @{ Version = $pending; Label = 'pending' }
    }
    WrongVersion {
      @{ Version = "${newer}0"; Label = 'wrong new' }
      @{ Version = "${pending}0"; Label = 'wrong pending' }
    }
  }
  $heading = ($Product -ceq 'CrystalMarkRetro' -and $Language -ceq 'ja') ? 'h2' : 'h3'
  $body = foreach ($entry in $entries) {
    "<$heading>$($entry.Version) [2026/01/02]</$heading>"
    "<p>$Language $($entry.Label) common fix.</p><ul>"
    foreach ($edition in $families[$Product].Editions) {
      "<li>$Language $($entry.Label) $edition fix. [$($editionLabels[$edition])]</li>"
    }
    '<li>Other publisher edition only. [Tsukumo Tokka Edition]</li></ul>'
  }
  # Ignore a version lookalike outside the history's entry container.
  @{ Content = "<aside><$heading>$pending [2026/01/02]</$heading><p>Outside history.</p></aside><div class='post-content entry'>$($body -join '')</div>" }
}

function Get-CrystalFixtureHash ($Url) {
  [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes("fixture:$Url")))
}
