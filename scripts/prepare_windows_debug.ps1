param(
    [Parameter(Mandatory)]
    [ValidateSet('x64', 'arm64')]
    [string]$Architecture
)

$hostArchitecture = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
$expectedArchitecture = if ($Architecture -eq 'x64') { 'AMD64' } else { 'ARM64' }
if ($expectedArchitecture -ne $hostArchitecture) {
    throw "Flutter can only debug Windows for the host architecture ($hostArchitecture). Select the matching VS Code profile."
}

$platform = switch ($Architecture) {
    'x64' { 'WindowsX64' }
    'arm64' { 'WindowsArm64' }
}
& (Join-Path $PSScriptRoot 'build_mashin_engine/build_mashin_engine.ps1') -Profile Debug -PlatformSelection $platform
exit $LASTEXITCODE