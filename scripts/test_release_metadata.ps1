$ErrorActionPreference = 'Stop'
$metadataScript = Join-Path $PSScriptRoot 'release_metadata.ps1'
$configuration = Get-Content (Join-Path $PSScriptRoot '../release.json') -Raw | ConvertFrom-Json
$beforeBuild = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$automatic = & $metadataScript $configuration
$generated = $automatic.ReleaseJson | ConvertFrom-Json
if ($generated.build -isnot [long] -or $generated.build -ne $automatic.Build -or $generated.version -cne $configuration.version) {
    throw 'The generated release.json must carry the numeric UTC stamp and product version.'
}
$instant = $automatic.BuildNumber + 1577836800L
if ($instant -lt $beforeBuild -or $instant -gt [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() -or
    $automatic.Build -ne [long][DateTimeOffset]::FromUnixTimeSeconds($instant).UtcDateTime.ToString('yyyyMMddHHmmss')) {
    throw 'The default build timestamp must come from the current UTC clock.'
}

# The same build instant must yield the same identity across time zones and targets.
$configuration.version = '0.0.5-beta.4'
$beta = & $metadataScript $configuration ([DateTimeOffset]'2026-12-29T11:00:00+01:00')
if ($beta.Tag -cne 'v0.0.5-beta.4' -or $beta.Build -ne 20261229100000L -or
    $beta.Channel -cne 'beta' -or $null -ne $configuration.build) {
    throw 'UTC builds must preserve the tag and leave the configuration untouched.'
}
$rebuilt = & $metadataScript $configuration ([DateTimeOffset]'2026-12-29T10:00:01Z')
if ($rebuilt.Tag -cne $beta.Tag -or $rebuilt.Build -ne 20261229100001L -or
    $rebuilt.BuildNumber -ne $beta.BuildNumber + 1 -or [version]$rebuilt.MsiVersion -le [version]$beta.MsiVersion) {
    throw 'Rebuilding the same version must advance the UTC build and installer versions.'
}

# Cross midnight and a low-word rollover without losing installer ordering.
$previous = $null
$start = [DateTimeOffset]'2026-12-29T23:59:58Z'
foreach ($version in '0.0.5-dev.1', '0.0.5-beta.4', '0.0.5-dev.2', '0.0.5', '0.0.5-dev.3') {
    $configuration.version = $version
    $next = & $metadataScript $configuration $start
    if ($previous -and ($next.Build -le $previous.Build -or
        $next.BuildNumber -ne $previous.BuildNumber + 1 -or
        [version]$next.MsiVersion -le [version]$previous.MsiVersion)) {
        throw "Installer versions did not increase for $version."
    }
    $expectedChannel = if ($version -match '-(dev|beta)') { $Matches[1] } else { 'stable' }
    if ($next.Channel -cne $expectedChannel -or $next.Tag -cne "v$version") {
        throw "Unexpected channel or tag for $version."
    }
    $previous = $next
    $start = $start.AddSeconds(1)
}
$rollover = [DateTimeOffset]::FromUnixTimeSeconds(1577836800L + 33554432)
$before = & $metadataScript $configuration ($rollover.AddSeconds(-1))
$after = & $metadataScript $configuration $rollover
if ($before.MsiVersion -cne '1.255.65535' -or $after.MsiVersion -cne '2.0.0') {
    throw 'MSI version fields must carry into the next field.'
}
Write-Host 'Release metadata checks passed.'
