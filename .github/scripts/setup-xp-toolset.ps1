. (Join-Path $PSScriptRoot 'common.ps1')

$vsPath = Get-VSInstallPath
$buildToolsPath = 'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools'
$bootstrapper = Join-Path $env:TEMP 'vs_BuildTools_2022.exe'

function Find-XpToolsetRoot {
    param([string]$VisualStudioPath)
    $vcRoot = Join-Path $VisualStudioPath 'MSBuild\Microsoft\VC'
    if (-not (Test-Path $vcRoot)) { return $null }
    return Get-ChildItem -Path $vcRoot -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path (Join-Path $_.FullName 'Platforms\Win32\PlatformToolsets\v141_xp') } |
        Select-Object -First 1
}

function Get-V141ToolsPath {
    param([string]$Root)
    $msvcRoot = Join-Path $Root 'VC\Tools\MSVC'
    if (-not (Test-Path $msvcRoot)) { return $null }
    return Get-ChildItem $msvcRoot -Directory |
        Where-Object { $_.Name -like '14.16*' } |
        Sort-Object Name -Descending |
        Select-Object -First 1
}

function Write-VSDiagnostics {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    Write-Host '==== vswhere -all ===='
    & $vswhere -all -products * -format json
    Write-Host '==== searching for v141_xp ===='
    foreach ($root in @(
            'C:\Program Files\Microsoft Visual Studio',
            'C:\Program Files (x86)\Microsoft Visual Studio'
        )) {
        if (Test-Path $root) {
            Get-ChildItem -Path $root -Recurse -Directory -Filter 'v141_xp' -ErrorAction SilentlyContinue |
                Select-Object -ExpandProperty FullName
        }
    }
    Write-Host '==== recent VS installer logs ===='
    Get-ChildItem $env:TEMP -Filter 'dd_*.log' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 8 FullName, Length, LastWriteTime
}

function Copy-XpToolsetIntoVS {
    param(
        [string]$SourceInstall,
        [string]$DestinationInstall
    )
    $sourceToolsetRoot = Find-XpToolsetRoot -VisualStudioPath $SourceInstall
    if (-not $sourceToolsetRoot) {
        throw "v141_xp toolset was not found in $SourceInstall"
    }

    $destVcRoot = Join-Path $DestinationInstall 'MSBuild\Microsoft\VC'
    Write-Host "Copying $($sourceToolsetRoot.FullName) -> $destVcRoot"
    New-Item -ItemType Directory -Force -Path $destVcRoot | Out-Null
    Copy-Item -Path $sourceToolsetRoot.FullName -Destination $destVcRoot -Recurse -Force

    $v141Tools = Get-V141ToolsPath -Root $SourceInstall
    if (-not $v141Tools) {
        throw "MSVC v141 compiler tools were not found in $SourceInstall"
    }
    $destMsvc = Join-Path $DestinationInstall 'VC\Tools\MSVC'
    New-Item -ItemType Directory -Force -Path $destMsvc | Out-Null
    Write-Host "Copying $($v141Tools.FullName) -> $destMsvc"
    Copy-Item -Path $v141Tools.FullName -Destination $destMsvc -Recurse -Force
}

if (-not (Find-XpToolsetRoot -VisualStudioPath $vsPath)) {
    Write-Host "v141_xp is missing from $vsPath. Installing Visual Studio 2022 Build Tools with WinXP support."
    if (-not (Test-Path $bootstrapper)) {
        Invoke-Download -Url 'https://aka.ms/vs/17/release/vs_BuildTools.exe' -OutFile $bootstrapper
    }

    # Quote installPath explicitly. Start-Process argument arrays do not reliably
    # quote paths that contain spaces or parentheses.
    $argList = @(
        '--quiet --wait --norestart --nocache'
        "--installPath `"$buildToolsPath`""
        '--add Microsoft.VisualStudio.Workload.VCTools'
        '--add Microsoft.VisualStudio.Component.VC.v141.x86.x64'
        '--add Microsoft.VisualStudio.Component.WinXP'
        '--includeRecommended'
    ) -join ' '

    Write-Host "Running: $bootstrapper $argList"
    $proc = Start-Process -FilePath $bootstrapper -ArgumentList $argList -Wait -PassThru
    Write-Host "VS Build Tools installer exit code: $($proc.ExitCode)"
    if ($proc.ExitCode -ne 0 -and $proc.ExitCode -ne 3010) {
        Write-VSDiagnostics
        throw "Visual Studio 2022 Build Tools install failed with exit code $($proc.ExitCode)"
    }

    if (-not (Find-XpToolsetRoot -VisualStudioPath $buildToolsPath)) {
        Write-VSDiagnostics
        throw "v141_xp toolset was not installed into $buildToolsPath"
    }

    Copy-XpToolsetIntoVS -SourceInstall $buildToolsPath -DestinationInstall $vsPath

    $sdk71 = 'C:\Program Files (x86)\Microsoft SDKs\Windows\v7.1A'
    if (-not (Test-Path $sdk71)) {
        Write-Host "Windows SDK 7.1A was not found at $sdk71"
    }
}

if (-not (Find-XpToolsetRoot -VisualStudioPath $vsPath)) {
    Write-VSDiagnostics
    throw "v141_xp is still unavailable for $vsPath"
}

Write-Host "v141_xp is available for $vsPath"
