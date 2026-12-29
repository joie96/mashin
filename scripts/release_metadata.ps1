param(
    [pscustomobject]$Configuration = (Get-Content (Join-Path $PSScriptRoot '../release.json') -Raw | ConvertFrom-Json),
    [DateTimeOffset]$BuildTime = [DateTimeOffset]::UtcNow,
    [switch]$DebugBuild
)

$ErrorActionPreference = 'Stop'
if ($Configuration.version -cnotmatch '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-(dev|beta)\.[1-9][0-9]*)?$') {
    throw 'Set version to major.minor.patch, major.minor.patch-beta.N or major.minor.patch-dev.N.'
}
$channel = if ($Matches[4]) { $Matches[4] } else { 'stable' }

# Seconds since 2020 keep Android within its limit until 2086. MSI compares 8/8/16 bits.
$buildNumber = $BuildTime.ToUnixTimeSeconds() - 1577836800L
if ($buildNumber -lt 1 -or $buildNumber -gt 2100000000) {
    throw 'Build time is outside the supported Android versionCode range.'
}
$msiVersion = '{0}.{1}.{2}' -f ($buildNumber -shr 24), (($buildNumber -shr 16) -band 255), ($buildNumber -band 65535)
$release = $Configuration.PSObject.Copy()
$stamp = [long]$BuildTime.UtcDateTime.ToString('yyyyMMddHHmmss', [Globalization.CultureInfo]::InvariantCulture)
$releaseJson = [ordered]@{ version = $release.version; build = $stamp } | ConvertTo-Json
if ($DebugBuild) {
    $directory = Join-Path $PSScriptRoot '../build/debug'
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $directory 'release.json'), $releaseJson)
    return
}
$release | Add-Member -NotePropertyName ReleaseJson -NotePropertyValue $releaseJson
$release | Add-Member -NotePropertyName Build -NotePropertyValue $stamp
$release | Add-Member -NotePropertyName Channel -NotePropertyValue $channel
$release | Add-Member -NotePropertyName BuildNumber -NotePropertyValue $buildNumber
$release | Add-Member -NotePropertyName MsiVersion -NotePropertyValue $msiVersion
$release | Add-Member -NotePropertyName Tag -NotePropertyValue "v$($release.version)"
return $release
