param(
    [string]$RequestedVersion = ''
)

. (Join-Path $PSScriptRoot 'common.ps1')

$repoRoot = Get-RepoRoot
$version = $RequestedVersion.Trim()

if (-not $version -and $env:GITHUB_REF_TYPE -eq 'tag' -and $env:GITHUB_REF_NAME) {
    $version = $env:GITHUB_REF_NAME
}

if (-not $version) {
    $header = Join-Path $repoRoot 'VirtualKD-Redux\vkdversion.h'
    $match = Select-String -Path $header -Pattern '#define\s+VIRTUALKD_REDUX_VERSION_STR\s+"([^"]+)"' | Select-Object -First 1
    if (-not $match) {
        throw "Could not read VIRTUALKD_REDUX_VERSION_STR from $header"
    }
    $version = $match.Matches[0].Groups[1].Value
}

if ($version -notmatch '^[0-9A-Za-z][0-9A-Za-z._-]*$') {
    throw "Invalid version string: $version"
}

if ($env:GITHUB_OUTPUT) {
    "version=$version" | Out-File -FilePath $env:GITHUB_OUTPUT -Append -Encoding utf8
}
Write-Host "Release version: $version"
