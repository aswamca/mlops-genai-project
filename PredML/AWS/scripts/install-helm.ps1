param(
    [Parameter(Mandatory = $true)][string]$ToolsDirectory
)

$ErrorActionPreference = "Stop"
$version = "v3.19.0"
$archive = Join-Path $env:TEMP "helm-$version-windows-amd64.zip"
$expanded = Join-Path $env:TEMP "helm-$version-windows-amd64"
$destination = Join-Path $ToolsDirectory "helm.exe"
$url = "https://get.helm.sh/helm-$version-windows-amd64.zip"
$expectedHash = "6488630c2e5d5945ed990fa02fd9e99f9c6792cdbcd79eb264b6cfb90179d2d1"

New-Item -ItemType Directory -Force -Path $ToolsDirectory | Out-Null
Invoke-WebRequest -Uri $url -OutFile $archive
$actualHash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actualHash -ne $expectedHash) {
    throw "Helm archive checksum mismatch."
}

if (Test-Path -LiteralPath $expanded) {
    Remove-Item -LiteralPath $expanded -Recurse -Force
}
Expand-Archive -LiteralPath $archive -DestinationPath $expanded -Force
Copy-Item -LiteralPath (Join-Path $expanded "windows-amd64\helm.exe") -Destination $destination -Force
& $destination version --short
if ($LASTEXITCODE -ne 0) {
    throw "Helm did not start successfully."
}
