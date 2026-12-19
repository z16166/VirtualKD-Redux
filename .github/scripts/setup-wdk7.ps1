param(
    [string]$InstallRoot = ''
)

. (Join-Path $PSScriptRoot 'common.ps1')

if (-not $InstallRoot) {
    $tempRoot = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { Join-Path $env:TEMP 'wdk7-ci' }
    $InstallRoot = Join-Path $tempRoot 'wdk7'
}

$isoUrl = 'https://download.microsoft.com/download/4/A/2/4A25C7D5-EFBE-4182-B6A9-AE6850409A78/GRMWDK_EN_7600_1.ISO'
$workRoot = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { Join-Path $env:TEMP 'wdk7-ci' }
$isoPath = Join-Path $workRoot 'GRMWDK_EN_7600_1.ISO'
$extractRoot = Join-Path $workRoot 'wdk7-iso'
$wdkRoot = Join-Path $InstallRoot '7600.16385.1'

function Test-WdkRoot {
    param([string]$Path)
    $required = @(
        (Join-Path $Path 'inc\ddk\ntddk.h'),
        (Join-Path $Path 'inc\api\ntdef.h'),
        (Join-Path $Path 'inc\crt\stdio.h'),
        (Join-Path $Path 'lib\wxp\i386\ntoskrnl.lib'),
        (Join-Path $Path 'lib\wnet\amd64\ntoskrnl.lib'),
        (Join-Path $Path 'lib\wxp\i386\hal.lib'),
        (Join-Path $Path 'lib\wnet\amd64\hal.lib')
    )
    foreach ($item in $required) {
        if (-not (Test-Path $item)) { return $false }
    }
    return $true
}

function Find-ExtractedWdkRoot {
    param([string]$SearchRoot)
    $header = Get-ChildItem -Path $SearchRoot -Recurse -Filter ntddk.h -ErrorAction SilentlyContinue |
        Where-Object { $_.Directory.Name -eq 'ddk' } |
        Select-Object -First 1
    if (-not $header) { return $null }
    return $header.Directory.Parent.Parent.FullName
}

function Copy-DirectoryContents {
    param(
        [string]$Source,
        [string]$Destination
    )
    if (-not (Test-Path $Source)) { return }
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    Copy-Item -Path (Join-Path $Source '*') -Destination $Destination -Recurse -Force
}

if (Test-WdkRoot $wdkRoot) {
    Write-Host "WDK 7.1 already present at $wdkRoot"
} else {
    if (-not (Test-Path $isoPath) -or ((Get-Item $isoPath).Length -lt 600MB)) {
        Invoke-Download -Url $isoUrl -OutFile $isoPath
    }

    if (Test-Path $extractRoot) { Remove-Item $extractRoot -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $extractRoot | Out-Null

    $sevenZip = Get-SevenZip
    Write-Host "Extracting WDK ISO with $sevenZip"
    & $sevenZip x $isoPath "-o$extractRoot" -y | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Failed to extract WDK ISO.' }

    $msiDir = Join-Path $extractRoot 'WDK'
    if (-not (Test-Path $msiDir)) {
        $msiDir = $extractRoot
    }

    $msiNames = @(
        'headers.msi',
        'libs_x86fre.msi',
        'libs_x64fre.msi',
        'buildtools_x86fre.msi',
        'buildtools_x64fre.msi'
    )

    $msiExtractRoot = Join-Path $workRoot 'wdk7-msi'
    if (Test-Path $msiExtractRoot) { Remove-Item $msiExtractRoot -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $msiExtractRoot | Out-Null

    foreach ($msiName in $msiNames) {
        $msiPath = Join-Path $msiDir $msiName
        if (-not (Test-Path $msiPath)) {
            $found = Get-ChildItem -Path $extractRoot -Recurse -Filter $msiName | Select-Object -First 1
            if (-not $found) { throw "WDK package $msiName was not found in the ISO." }
            $msiPath = $found.FullName
        }

        $target = Join-Path $msiExtractRoot ([IO.Path]::GetFileNameWithoutExtension($msiName))
        New-Item -ItemType Directory -Force -Path $target | Out-Null
        Write-Host "Administrative extract: $msiName"
        $proc = Start-Process -FilePath 'msiexec.exe' -ArgumentList @('/a', "`"$msiPath`"", '/qn', "TARGETDIR=`"$target`"") -Wait -PassThru
        if ($proc.ExitCode -ne 0) {
            throw "msiexec failed for $msiName with exit code $($proc.ExitCode)"
        }
    }

    $extracted = Find-ExtractedWdkRoot -SearchRoot $msiExtractRoot
    if (-not $extracted) {
        throw 'Could not locate extracted WDK headers.'
    }

    if (Test-Path $wdkRoot) { Remove-Item $wdkRoot -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $wdkRoot | Out-Null
    Copy-DirectoryContents -Source (Join-Path $extracted 'inc') -Destination (Join-Path $wdkRoot 'inc')
    Copy-DirectoryContents -Source (Join-Path $extracted 'lib') -Destination (Join-Path $wdkRoot 'lib')
    Copy-DirectoryContents -Source (Join-Path $extracted 'bin') -Destination (Join-Path $wdkRoot 'bin')

    Get-ChildItem -Path $msiExtractRoot -Directory | ForEach-Object {
        $candidate = Find-ExtractedWdkRoot -SearchRoot $_.FullName
        if (-not $candidate) {
            $libHit = Get-ChildItem -Path $_.FullName -Recurse -Filter ntoskrnl.lib -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($libHit) {
                $libRoot = $libHit.Directory
                while ($libRoot -and $libRoot.Name -ne 'lib') { $libRoot = $libRoot.Parent }
                if ($libRoot) { $candidate = $libRoot.Parent.FullName }
            }
        }
        if ($candidate) {
            Copy-DirectoryContents -Source (Join-Path $candidate 'inc') -Destination (Join-Path $wdkRoot 'inc')
            Copy-DirectoryContents -Source (Join-Path $candidate 'lib') -Destination (Join-Path $wdkRoot 'lib')
            Copy-DirectoryContents -Source (Join-Path $candidate 'bin') -Destination (Join-Path $wdkRoot 'bin')
        }
    }

    # The fre library MSIs put the full import libraries under lib\win7.
    # Kernel projects in this repo still link against lib\wxp and lib\wnet.
    $libMap = @{
        'lib\win7\i386'  = 'lib\wxp\i386'
        'lib\win7\amd64' = 'lib\wnet\amd64'
    }
    foreach ($pair in $libMap.GetEnumerator()) {
        $source = Join-Path $wdkRoot $pair.Key
        $destination = Join-Path $wdkRoot $pair.Value
        if (-not (Test-Path $source)) {
            throw "Expected WDK library folder was not extracted: $source"
        }
        New-Item -ItemType Directory -Force -Path $destination | Out-Null
        Copy-Item -Path (Join-Path $source '*') -Destination $destination -Force
    }

    if (-not (Test-WdkRoot $wdkRoot)) {
        throw "Extracted WDK is incomplete at $wdkRoot"
    }
}

$env:WDK7_PATH = $wdkRoot
if ($env:GITHUB_ENV) {
    "WDK7_PATH=$wdkRoot" | Out-File -FilePath $env:GITHUB_ENV -Append -Encoding utf8
}
Write-Host "WDK7_PATH=$wdkRoot"
