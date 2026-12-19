. (Join-Path $PSScriptRoot 'common.ps1')

$repoRoot = Get-RepoRoot
$solutionDir = Join-Path $repoRoot 'VirtualKD-Redux'
$solution = Join-Path $solutionDir 'VirtualKD-Redux.sln'
$msbuild = Get-MSBuildPath

if (-not $env:WDK7_PATH) {
    throw 'WDK7_PATH is not set.'
}
if (-not $env:VBOX_INTEROP -or -not (Test-Path $env:VBOX_INTEROP)) {
    throw 'VBOX_INTEROP is not set. Run register-vbox-typelib.ps1 first.'
}

Push-Location $solutionDir
try {
    foreach ($platform in @('Win32', 'x64')) {
        Write-Host "Building Release|$platform"
        & $msbuild $solution /m /nologo /p:Configuration=Release /p:Platform=$platform /p:WDK7_PATH="$($env:WDK7_PATH)" /p:VirtualBoxInterop="$($env:VBOX_INTEROP)"
        if ($LASTEXITCODE -ne 0) {
            throw "MSBuild failed for Release|$platform"
        }
    }
} finally {
    Pop-Location
}
