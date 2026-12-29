function Get-WindowsPackagingWix {
    param(
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [string]$WixPath
    )

    $requiredVersion = '5.0.2'
    $extensionName = 'WixToolset.UI.wixext'
    $installCommand = 'dotnet tool install wix --version 5.0.2 --tool-path ./build/tools/wix'
    if (-not $WixPath) {
        $localWix = Join-Path $WorkspaceRoot 'build/tools/wix/wix.exe'
        $WixPath = if (Test-Path $localWix -PathType Leaf) { $localWix } else { 'wix' }
    }
    $wixCommand = Get-Command $WixPath -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $wixCommand) { throw "WiX $requiredVersion not found ($WixPath). From the repository root run: $installCommand" }

    $localDotnet = Join-Path $WorkspaceRoot 'build/tools/dotnet'
    if ($wixCommand.Source -eq (Join-Path $WorkspaceRoot 'build/tools/wix/wix.exe') -and
        (Test-Path (Join-Path $localDotnet 'dotnet.exe') -PathType Leaf)) {
        $env:DOTNET_ROOT = $localDotnet
        $env:DOTNET_ROLL_FORWARD = 'Major'
    }

    $wixVersion = (& $wixCommand.Source --version | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $wixVersion -notmatch ('^' + [regex]::Escape($requiredVersion) + '(?:\+\S+)?$')) {
        throw "MSI packaging requires WiX $requiredVersion; '$($wixCommand.Source)' reported '$wixVersion'. From the repository root run: $installCommand"
    }

    $installedExtensions = @(& $wixCommand.Source extension list -g)
    if ($LASTEXITCODE -ne 0 -or $installedExtensions -notcontains "$extensionName $requiredVersion") {
        throw "MSI packaging requires $extensionName/$requiredVersion. Run: & '$($wixCommand.Source)' extension add -g $extensionName/$requiredVersion"
    }

    return [pscustomobject]@{
        Path = $wixCommand.Source
        UiExtension = "$extensionName/$requiredVersion"
    }
}