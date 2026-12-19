param(
    [Parameter(Mandatory = $true)][string]$Series
)

. (Join-Path $PSScriptRoot 'common.ps1')

function Get-LatestVirtualBoxPatch {
    param([string]$Series)
    $index = Invoke-WebRequest -Uri 'https://download.virtualbox.org/virtualbox/' -UseBasicParsing
    $pattern = [regex]::Escape($Series) + '\.(\d+)/'
    $patches = [regex]::Matches($index.Content, $pattern) |
        ForEach-Object { [int]$_.Groups[1].Value } |
        Sort-Object -Descending
    if (-not $patches) {
        throw "No VirtualBox releases found for series $Series"
    }
    return "$Series.$($patches[0])"
}

function Get-TlbImpPath {
    $candidates = @(
        'C:\Program Files (x86)\Microsoft SDKs\Windows\v10.0A\bin\NETFX 4.8.1 Tools\TlbImp.exe',
        'C:\Program Files (x86)\Microsoft SDKs\Windows\v10.0A\bin\NETFX 4.8 Tools\TlbImp.exe',
        'C:\Program Files (x86)\Microsoft SDKs\Windows\v10.0A\bin\NETFX 4.8 Tools\x64\TlbImp.exe'
    )
    foreach ($path in $candidates) {
        if (Test-Path $path) { return $path }
    }
    $found = Get-ChildItem 'C:\Program Files (x86)\Microsoft SDKs\Windows' -Recurse -Filter TlbImp.exe -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($found) { return $found.FullName }
    throw 'TlbImp.exe was not found.'
}

$version = Get-LatestVirtualBoxPatch -Series $Series
$dirUrl = "https://download.virtualbox.org/virtualbox/$version/"
$dirHtml = (Invoke-WebRequest -Uri $dirUrl -UseBasicParsing).Content
$sdkMatch = [regex]::Match($dirHtml, "VirtualBoxSDK-$([regex]::Escape($version))-\d+\.zip")
if (-not $sdkMatch.Success) {
    throw "VirtualBox SDK zip was not found for $version"
}

$workRoot = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { Join-Path $env:TEMP 'vbox-sdk' }
$sdkZip = Join-Path $workRoot $sdkMatch.Value
$sdkExtract = Join-Path $workRoot ("VirtualBoxSDK-" + $version)
if (-not (Test-Path $sdkZip)) {
    Invoke-Download -Url ($dirUrl + $sdkMatch.Value) -OutFile $sdkZip
}
if (Test-Path $sdkExtract) { Remove-Item $sdkExtract -Recurse -Force }
New-Item -ItemType Directory -Force -Path $sdkExtract | Out-Null
& (Get-SevenZip) x $sdkZip "-o$sdkExtract" -y | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Failed to extract $sdkZip" }

$tlb = Get-ChildItem -Path $sdkExtract -Recurse -Filter 'VirtualBox.tlb' | Select-Object -First 1
if (-not $tlb) { throw "VirtualBox.tlb was not found in the $version SDK." }

$repoRoot = Get-RepoRoot
$interopDir = Join-Path $repoRoot 'VirtualKD-Redux\Build\VBoxInterop'
New-Item -ItemType Directory -Force -Path $interopDir | Out-Null
$interop = Join-Path $interopDir 'VirtualBox.dll'
Write-Host "Generating interop from $($tlb.FullName) for VirtualBox $version"
& (Get-TlbImpPath) $tlb.FullName /namespace:VirtualBox /out:$interop /silent
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $interop)) {
    throw "TlbImp failed for VirtualBox $version"
}

$env:VBOX_INTEROP = $interop
if ($env:GITHUB_ENV) {
    "VBOX_SERIES=$Series" | Out-File -FilePath $env:GITHUB_ENV -Append -Encoding utf8
    "VBOX_VERSION=$version" | Out-File -FilePath $env:GITHUB_ENV -Append -Encoding utf8
    "VBOX_INTEROP=$interop" | Out-File -FilePath $env:GITHUB_ENV -Append -Encoding utf8
}
Write-Host "VirtualBox interop ready: $interop"
