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

    Install-V141ToolsVersionProps -SourceInstall $SourceInstall -DestinationInstall $DestinationInstall -ToolsVersion $v141Tools.Name
}

function Install-V141ToolsVersionProps {
    param(
        [string]$SourceInstall,
        [string]$DestinationInstall,
        [string]$ToolsVersion
    )

    # v141_xp selects PlatformToolsetVersion 141, then MSBuild looks up
    # VC\Auxiliary\Build\Microsoft.VCToolsVersion.v141.default.props.
    # Copying only the v150 toolset and 14.16 compiler leaves that file missing,
    # so VS 2026 silently falls back to the current 14.5x compiler.
    $sourceAux = Join-Path $SourceInstall 'VC\Auxiliary\Build'
    $destAux = Join-Path $DestinationInstall 'VC\Auxiliary\Build'
    New-Item -ItemType Directory -Force -Path $destAux | Out-Null

    foreach ($name in @(
            'Microsoft.VCToolsVersion.v141.default.props',
            'Microsoft.VCToolsVersion.v141.default.txt'
        )) {
        $sourceFile = Join-Path $sourceAux $name
        if (Test-Path $sourceFile) {
            Write-Host "Copying $sourceFile -> $destAux"
            Copy-Item -Path $sourceFile -Destination $destAux -Force
        }
    }

    foreach ($dirName in @('v141', $ToolsVersion)) {
        $sourceDir = Join-Path $sourceAux $dirName
        if (Test-Path $sourceDir) {
            Write-Host "Copying $sourceDir -> $destAux"
            Copy-Item -Path $sourceDir -Destination $destAux -Recurse -Force
        }
    }

    $destProps = Join-Path $destAux 'Microsoft.VCToolsVersion.v141.default.props'
    if (-not (Test-Path $destProps)) {
        Write-Host "Writing $destProps to pin VCToolsVersion=$ToolsVersion"
        @"
<?xml version="1.0" encoding="utf-8"?>
<Project ToolsVersion="4.0" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <PropertyGroup>
    <VCToolsVersion Condition="'`$(VCToolsVersion)' == ''">$ToolsVersion</VCToolsVersion>
  </PropertyGroup>
</Project>
"@ | Set-Content -Path $destProps -Encoding UTF8
    }
}

function Assert-V141CompilerReady {
    param([string]$VisualStudioPath)

    $tools = Get-V141ToolsPath -Root $VisualStudioPath
    if (-not $tools) {
        throw "MSVC 14.16 tools were not found in $VisualStudioPath"
    }

    $cl = Join-Path $tools.FullName 'bin\HostX86\x86\cl.exe'
    if (-not (Test-Path $cl)) {
        throw "v141 compiler was not found at $cl"
    }

    $atl = Join-Path $tools.FullName 'atlmfc\include\atlbase.h'
    $afxres = Join-Path $tools.FullName 'atlmfc\include\afxres.h'
    if (-not (Test-Path $atl) -or -not (Test-Path $afxres)) {
        throw "v141 ATL/MFC headers were not found under $($tools.FullName)\atlmfc\include"
    }

    $props = Join-Path $VisualStudioPath 'VC\Auxiliary\Build\Microsoft.VCToolsVersion.v141.default.props'
    if (-not (Test-Path $props)) {
        throw "v141 toolset version props were not found at $props"
    }

    Write-Host "v141 compiler: $cl"
    Write-Host "v141 ATL headers: $atl"
    Write-Host "v141 version props: $props"
}

$vsAtl = $null
$vsTools = Get-V141ToolsPath -Root $vsPath
if ($vsTools) {
    $vsAtl = Join-Path $vsTools.FullName 'atlmfc\include\atlbase.h'
}

if (-not (Find-XpToolsetRoot -VisualStudioPath $vsPath) -or -not $vsAtl -or -not (Test-Path $vsAtl)) {
    Write-Host "v141_xp/ATL is missing from $vsPath. Installing Visual Studio 2022 Build Tools with WinXP support."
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
        '--add Microsoft.VisualStudio.Component.VC.v141.ATL'
        '--add Microsoft.VisualStudio.Component.VC.v141.MFC'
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

$v141Tools = Get-V141ToolsPath -Root $vsPath
$sourceV141Tools = Get-V141ToolsPath -Root $buildToolsPath
$destAtl = if ($v141Tools) { Join-Path $v141Tools.FullName 'atlmfc\include\atlbase.h' } else { $null }
if ((-not $v141Tools -or -not (Test-Path $destAtl)) -and $sourceV141Tools) {
    $destMsvc = Join-Path $vsPath 'VC\Tools\MSVC'
    New-Item -ItemType Directory -Force -Path $destMsvc | Out-Null
    Write-Host "Copying $($sourceV141Tools.FullName) -> $destMsvc"
    Copy-Item -Path $sourceV141Tools.FullName -Destination $destMsvc -Recurse -Force
    $v141Tools = Get-V141ToolsPath -Root $vsPath
}

$propsSource = $buildToolsPath
if (-not (Test-Path (Join-Path $propsSource 'VC\Auxiliary\Build'))) {
    $propsSource = $vsPath
}
$toolsVersion = if ($v141Tools) { $v141Tools.Name } else { '14.16.27023' }
Install-V141ToolsVersionProps -SourceInstall $propsSource -DestinationInstall $vsPath -ToolsVersion $toolsVersion
Assert-V141CompilerReady -VisualStudioPath $vsPath

Write-Host "v141_xp is available for $vsPath"
