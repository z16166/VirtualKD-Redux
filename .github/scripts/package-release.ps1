param(
    [Parameter(Mandatory = $true)][string]$Version
)

. (Join-Path $PSScriptRoot 'common.ps1')

$repoRoot = Get-RepoRoot
$buildRoot = Join-Path $repoRoot 'VirtualKD-Redux\Build'
$stage = Join-Path $buildRoot 'ReleasePackage'
$zipPath = Join-Path $repoRoot ("VirtualKD-Redux-{0}.zip" -f $Version)

New-Item -ItemType Directory -Force -Path $stage | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $stage 'target32') | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $stage 'target64') | Out-Null

$copies = @(
    @{ Src = Join-Path $buildRoot 'Win32\Release\kdclient32.dll'; Dst = Join-Path $stage 'kdclient32.dll' },
    @{ Src = Join-Path $buildRoot 'x64\Release\kdclient64.dll'; Dst = Join-Path $stage 'kdclient64.dll' },
    @{ Src = Join-Path $buildRoot 'x64\Release\vmmon64.exe'; Dst = Join-Path $stage 'vmmon64.exe' },
    @{ Src = Join-Path $buildRoot 'x64\Release\vmxpatch64.exe'; Dst = Join-Path $stage 'vmxpatch64.exe' },
    @{ Src = Join-Path $buildRoot 'Win32\Release\vminstall.exe'; Dst = Join-Path $stage 'target32\vminstall.exe' },
    @{ Src = Join-Path $buildRoot 'x64\Release\vminstall.exe'; Dst = Join-Path $stage 'target64\vminstall.exe' },
    @{ Src = Join-Path $buildRoot 'Win32\Release\kdbazis.dll'; Dst = Join-Path $stage 'target32\kdcom.dll' },
    @{ Src = Join-Path $buildRoot 'x64\Release\kdbazis.dll'; Dst = Join-Path $stage 'target64\kdcom.dll' }
)

foreach ($series in @('6.1', '7.0', '7.1', '7.2')) {
    $name = "VirtualBox{0}_Integration.exe" -f $series
    $copies += @{ Src = Join-Path $stage $name; Dst = Join-Path $stage $name }
}

foreach ($item in $copies) {
    if (-not (Test-Path $item.Src)) {
        throw "Missing release file: $($item.Src)"
    }
    if ($item.Src -ne $item.Dst) {
        Copy-Item $item.Src $item.Dst -Force
    }
}

if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zipPath -Force
Write-Host "Created $zipPath"
Get-ChildItem $stage -Recurse -File | Select-Object FullName, Length | Format-Table -AutoSize
