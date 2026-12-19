. (Join-Path $PSScriptRoot 'common.ps1')

$repoRoot = Get-RepoRoot
$solutionDir = Join-Path $repoRoot 'VirtualKD-Redux'
$solution = Join-Path $solutionDir 'VirtualKD-Redux.sln'
$msbuild = Get-MSBuildPath
$buildRoot = Join-Path $solutionDir 'Build'
$solutionDirMsbuild = $solutionDir.TrimEnd('\') + '\'

if (-not $env:WDK7_PATH) {
    throw 'WDK7_PATH is not set.'
}
if (-not $env:VBOX_INTEROP -or -not (Test-Path $env:VBOX_INTEROP)) {
    throw 'VBOX_INTEROP is not set. Run register-vbox-typelib.ps1 first.'
}

function Invoke-MSBuild {
    param(
        [Parameter(Mandatory = $true)][string]$Project,
        [Parameter(Mandatory = $true)][string[]]$Properties
    )
    $msbuildArgs = @($Project, '/m', '/nologo') + $Properties
    # Keep MSBuild stdout on the host. Returning it would make the caller treat
    # compiler output as the exit code.
    & $msbuild @msbuildArgs | Out-Host
    if ($null -eq $LASTEXITCODE) {
        return 0
    }
    return [int]$LASTEXITCODE
}

Push-Location $solutionDir
try {
    foreach ($platform in @('Win32', 'x64')) {
        Write-Host "Building Release|$platform"
        $solutionExit = Invoke-MSBuild -Project $solution -Properties @(
            "/p:Configuration=Release",
            "/p:Platform=$platform",
            "/p:WDK7_PATH=$($env:WDK7_PATH)",
            "/p:VirtualBoxInterop=$($env:VBOX_INTEROP)"
        )

        # vminstall is linked with v141_xp, but the shared user-mode Bazis libraries
        # are built with v145. Newer MSVC STL objects can reference helpers such as
        # ___std_mismatch_2 that the v141 linker cannot resolve. Rebuild those
        # libraries with v141_xp, then relink vminstall.
        Write-Host "Rebuilding user-mode Bazis libraries with v141_xp for vminstall|$platform"
        foreach ($project in @(
                'Lib\BazisLib\bzscore\bzscore-user.vcxproj',
                'Lib\BazisLib\bzshlp\bzshlp-user.vcxproj'
            )) {
            $libExit = Invoke-MSBuild -Project $project -Properties @(
                '/t:Rebuild',
                '/p:Configuration=Release-UserMode',
                "/p:Platform=$platform",
                '/p:PlatformToolset=v141_xp',
                "/p:SolutionDir=$solutionDirMsbuild",
                "/p:WDK7_PATH=$($env:WDK7_PATH)"
            )
            if ($libExit -ne 0) {
                throw "MSBuild failed for $project Release-UserMode|$platform with v141_xp"
            }
        }

        Write-Host "Relinking vminstall with v141_xp user-mode libraries|$platform"
        # Do not rebuild project references here: that would rebuild the Bazis
        # libraries with their default v145 toolset and restore the linker error.
        $vminstallExit = Invoke-MSBuild -Project 'Guest\vminstall\vminstall.vcxproj' -Properties @(
            '/t:Build',
            '/p:Configuration=Release',
            "/p:Platform=$platform",
            '/p:BuildProjectReferences=false',
            "/p:SolutionDir=$solutionDirMsbuild",
            "/p:WDK7_PATH=$($env:WDK7_PATH)"
        )
        if ($vminstallExit -ne 0) {
            throw "MSBuild failed for vminstall Release|$platform"
        }

        $required = @(
            (Join-Path $buildRoot "$platform\Release\vminstall.exe"),
            (Join-Path $buildRoot "$platform\Release\kdbazis.dll")
        )
        if ($platform -eq 'Win32') {
            $required += Join-Path $buildRoot 'Win32\Release\kdclient32.dll'
        } else {
            $required += @(
                (Join-Path $buildRoot 'x64\Release\kdclient64.dll'),
                (Join-Path $buildRoot 'x64\Release\vmmon64.exe'),
                (Join-Path $buildRoot 'x64\Release\vmxpatch64.exe')
            )
        }

        $missing = @($required | Where-Object { -not (Test-Path $_) })
        if ($missing.Count -gt 0) {
            throw "Release|$platform is missing outputs: $($missing -join ', ')"
        }
        if ($solutionExit -ne 0) {
            Write-Host "Solution build for Release|$platform reported errors, but required outputs are present after the vminstall relink."
        }
    }
} finally {
    Pop-Location
}
