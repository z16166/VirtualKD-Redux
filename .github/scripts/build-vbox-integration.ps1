param(
    [Parameter(Mandatory = $true)][string]$Series
)

. (Join-Path $PSScriptRoot 'common.ps1')

$repoRoot = Get-RepoRoot
$solutionDir = Join-Path $repoRoot 'VirtualKD-Redux'
$project = Join-Path $solutionDir 'Host\VirtualBoxIntegration\VirtualBoxIntegration.csproj'
$msbuild = Get-MSBuildPath
$output = Join-Path $solutionDir 'Build\AnyCPU\Release\VirtualBoxIntegration.exe'
$destDir = Join-Path $repoRoot 'VirtualKD-Redux\Build\ReleasePackage'
$dest = Join-Path $destDir ("VirtualBox{0}_Integration.exe" -f $Series)

& (Join-Path $PSScriptRoot 'register-vbox-typelib.ps1') -Series $Series
if (-not $env:VBOX_INTEROP -or -not (Test-Path $env:VBOX_INTEROP)) {
    throw "VirtualBox interop was not generated for series $Series"
}

Write-Host "Rebuilding VirtualBoxIntegration for series $Series"
& $msbuild $project /m /nologo /t:Rebuild /p:Configuration=Release /p:Platform=AnyCPU /p:SolutionDir="$solutionDir\\" /p:VirtualBoxInterop="$($env:VBOX_INTEROP)"
if ($LASTEXITCODE -ne 0) {
    throw "VirtualBoxIntegration rebuild failed for series $Series"
}
if (-not (Test-Path $output)) {
    throw "VirtualBoxIntegration.exe was not produced for series $Series"
}

New-Item -ItemType Directory -Force -Path $destDir | Out-Null
Copy-Item $output $dest -Force
Write-Host "Wrote $dest"
