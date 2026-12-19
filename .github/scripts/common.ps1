Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-RepoRoot {
    return (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
}

function Get-SevenZip {
    $candidates = @(
        'C:\Program Files\7-Zip\7z.exe',
        'C:\Program Files (x86)\7-Zip\7z.exe'
    )
    foreach ($path in $candidates) {
        if (Test-Path $path) { return $path }
    }
    $cmd = Get-Command 7z.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    throw '7-Zip was not found.'
}

function Invoke-Download {
    param(
        [Parameter(Mandatory = $true)][string]$Url,
        [Parameter(Mandatory = $true)][string]$OutFile
    )
    $dir = Split-Path -Parent $OutFile
    if ($dir) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    Write-Host "Downloading $Url"
    & curl.exe -L --fail --retry 3 --retry-delay 2 --max-time 900 -o $OutFile $Url
    if ($LASTEXITCODE -ne 0) {
        throw "Download failed: $Url"
    }
    if (-not (Test-Path $OutFile) -or ((Get-Item $OutFile).Length -le 0)) {
        throw "Downloaded file is missing or empty: $OutFile"
    }
}

function Get-VSInstallPath {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path $vswhere)) {
        throw "vswhere.exe was not found at $vswhere"
    }
    $path = & $vswhere -latest -products * -requires Microsoft.Component.MSBuild -property installationPath
    if (-not $path) {
        throw 'Visual Studio installation was not found.'
    }
    return $path.Trim()
}

function Get-MSBuildPath {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    $msbuild = & $vswhere -latest -products * -requires Microsoft.Component.MSBuild -find 'MSBuild\**\Bin\MSBuild.exe' |
        Select-Object -First 1
    if (-not $msbuild) {
        throw 'MSBuild.exe was not found.'
    }
    return $msbuild.Trim()
}
