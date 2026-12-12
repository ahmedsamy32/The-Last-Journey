param([string]$InputOsm)

$ErrorActionPreference = 'Stop'
$south = 30.5320
$west = 31.7680
$north = 30.5660
$east = 31.8050
$latitude = ($south + $north) / 2
$longitude = ($west + $east) / 2
$metersPerLon = 111320 * [Math]::Cos($latitude * [Math]::PI / 180)
$metersPerLat = 110860
$export = 'https://api.openstreetmap.org/api/0.6/map?bbox=31.7680,30.5320,31.8050,30.5660'
$invariant = [Globalization.CultureInfo]::InvariantCulture

function Tags($element) {
    $result = @{}
    foreach ($tag in $element.SelectNodes('tag')) {
        $result[$tag.GetAttribute('k')] = $tag.GetAttribute('v')
    }
    return $result
}

function Name($tags) {
    if ($tags['name:ar']) { return $tags['name:ar'] }
    if ($tags['name']) { return $tags['name'] }
    return ''
}

function Pos([double]$lat, [double]$lon) {
    return ,@(
        [Math]::Round(($lon - $longitude) * $metersPerLon, 2),
        [Math]::Round(($latitude - $lat) * $metersPerLat, 2)
    )
}

if (!$InputOsm) {
    $temp = [IO.Path]::GetTempFileName()
    try {
        & curl.exe --fail --silent --show-error --connect-timeout 15 --max-time 90 --user-agent 'LastDeliveryGame/1.0' -o $temp $export
        if ($LASTEXITCODE -ne 0) { throw "OpenStreetMap download failed ($LASTEXITCODE)" }
        [xml]$osm = [IO.File]::ReadAllText($temp)
    } finally {
        Remove-Item -LiteralPath $temp
    }
} else {
    [xml]$osm = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $InputOsm).Path)
}
if (!$osm.SelectSingleNode('/osm')) { throw 'Could not read an OpenStreetMap XML export' }

$widths = @{
    trunk=16; primary=14; secondary=11; tertiary=9; residential=7;
    unclassified=6.5; living_street=5; service=4;
    primary_link=8; secondary_link=7; tertiary_link=6
}
$map = [ordered]@{
    city = 'التل الكبير'
    source = $export
    license = 'ODbL-1.0'
    attribution = '© OpenStreetMap contributors'
    copyright = 'https://www.openstreetmap.org/copyright'
    center = @($latitude, $longitude)
    bbox = @($south, $west, $north, $east)
    bounds_meters = @{
        width = [Math]::Round(($east - $west) * $metersPerLon, 1)
        depth = [Math]::Round(($north - $south) * $metersPerLat, 1)
    }
    roads = [Collections.Generic.List[object]]::new()
    waterways = [Collections.Generic.List[object]]::new()
    railways = [Collections.Generic.List[object]]::new()
    neighborhoods = [Collections.Generic.List[object]]::new()
    landmarks = [Collections.Generic.List[object]]::new()
    buildings = [Collections.Generic.List[object]]::new()
}

function AddPlace($tags, $point) {
    $label = Name $tags
    if ($label -and ($tags.place -in @('suburb','neighbourhood','quarter','village','town','hamlet') -or
        $tags.landuse -eq 'residential')) {
        $map.neighborhoods.Add(@{name=$label; type=([string]$tags.place + [string]$tags.landuse); pos=$point})
    }
    if ($tags.highway -eq 'traffic_signals') {
        $map.landmarks.Add(@{name=$label; type='traffic_signals'; pos=$point})
    }
    $type = $tags.amenity
    if ($tags.railway -in @('station','halt')) { $type = 'station' }
    if ($type -in @('place_of_worship','school','hospital','marketplace','fuel','station')) {
        $map.landmarks.Add(@{name=$label; type=$type; religion=[string]$tags.religion; pos=$point})
    }
}

$nodes = @{}
foreach ($node in $osm.SelectNodes('/osm/node')) {
    $lat = [double]::Parse($node.GetAttribute('lat'), $invariant)
    $lon = [double]::Parse($node.GetAttribute('lon'), $invariant)
    $point = Pos $lat $lon
    $nodes[$node.GetAttribute('id')] = $point
    if ($lat -ge $south -and $lat -le $north -and $lon -ge $west -and $lon -le $east) {
        AddPlace (Tags $node) $point
    }
}

foreach ($way in $osm.SelectNodes('/osm/way')) {
    $tags = Tags $way
    $label = Name $tags
    $points = [Collections.Generic.List[object]]::new()
    foreach ($ref in $way.SelectNodes('nd')) {
        $id = $ref.GetAttribute('ref')
        if (!$nodes.ContainsKey($id)) {
            throw "Incomplete OSM way $($way.GetAttribute('id')): missing node $id"
        }
        $points.Add($nodes[$id])
    }
    if ($points.Count -lt 2) { continue }
    if ($tags.highway -and $widths.ContainsKey($tags.highway)) {
        $map.roads.Add(@{
            name=$label; type=$tags.highway; width=$widths[$tags.highway];
            bridge=[bool]($tags.bridge -and $tags.bridge -ne 'no');
            points=$points
        })
    }
    if ($tags.waterway -in @('canal','river','drain','ditch') -and $tags.tunnel -ne 'culvert') {
        $width = switch ($tags.waterway) { canal { 24 }; river { 16 }; drain { 8 }; default { 3 } }
        $map.waterways.Add(@{name=$label; type=$tags.waterway; width=$width; points=$points})
    }
    if ($tags.railway -eq 'rail') {
        $map.railways.Add(@{name=$label; width=3.6; points=$points})
    }
    $closed = $way.SelectSingleNode('nd[1]').ref -eq $way.SelectSingleNode('nd[last()]').ref
    if ($tags.building -and $tags.building -ne 'no' -and $closed -and $points.Count -ge 4) {
        $levels = 0
        [void][int]::TryParse([string]$tags['building:levels'], [ref]$levels)
        $map.buildings.Add(@{points=$points; levels=$levels})
    }
    $pointsForCenter = $points.ToArray()
    if ($closed) {
        $pointsForCenter = $pointsForCenter[0..($pointsForCenter.Length - 2)]
    }
    if ($tags.amenity -or $tags.place -or $tags.landuse -eq 'residential' -or $tags.railway -in @('station','halt')) {
        $sumX = 0.0
        $sumZ = 0.0
        foreach ($point in $pointsForCenter) { $sumX += $point[0]; $sumZ += $point[1] }
        $center = @([Math]::Round($sumX / $pointsForCenter.Length, 2), [Math]::Round($sumZ / $pointsForCenter.Length, 2))
        if ([Math]::Abs($center[0]) -le $map.bounds_meters.width / 2 -and
            [Math]::Abs($center[1]) -le $map.bounds_meters.depth / 2) {
            AddPlace $tags $center
        }
    }
}

# Named streets give usable area cues where OSM has no separate place node.
# The point is a street reference for the game, not a surveyed location.
foreach ($area in @(
    @{name='الحمادة'; street='شارع مسجد الحماده'},
    @{name='منشية الشهداء'; street='شارع منشية الشهداء'},
    @{name='التل الصغير'; street='شارع مدخل قريه التل الصغير'}
)) {
    $road = $map.roads | Where-Object name -eq $area.street | Select-Object -First 1
    if ($road) {
        $point = $road.points[[int][Math]::Floor($road.points.Count / 2)]
        if (!$map.neighborhoods.Where({ $_.name -eq $area.name }).Count) {
            $map.neighborhoods.Add(@{ name=$area.name; type='street_reference'; pos=$point; approximate=$true; street=$area.street })
        }
        if ($area.name -eq 'الحمادة' -and
            !$map.landmarks.Where({ $_.name -eq 'مسجد الحمادة القديم' }).Count) {
            $map.landmarks.Add(@{
                name='مسجد الحمادة القديم'; type='place_of_worship';
                religion='muslim'; pos=$point; approximate=$true; street=$area.street;
                name_source='https://alekhbary.com/مساجد-لها-تاريخ-مسجد-الحمادة-القديم-با/'
            })
        }
    }
}

if (!$map.roads.Count -or !$map.waterways.Count -or !$map.railways.Count) {
    throw 'The export is missing roads, waterways or railway geometry'
}
$target = Join-Path (Split-Path -Parent $PSScriptRoot) 'assets/maps/el_tal_el_kebir.json'
[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
$json = $map | ConvertTo-Json -Depth 9 -Compress
[IO.File]::WriteAllText($target, $json + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
foreach ($key in @('roads','waterways','railways','neighborhoods','landmarks','buildings')) {
    Write-Output "$key $($map[$key].Count)"
}
