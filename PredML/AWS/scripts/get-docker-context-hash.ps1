param(
    [Parameter(Mandatory = $true)][string]$ContextRoot,
    [Parameter(Mandatory = $true)][string]$DockerfilePath,
    [Parameter(Mandatory = $true)][string]$IncludePath
)

$ErrorActionPreference = 'Stop'

$root = (Resolve-Path -LiteralPath $ContextRoot).Path.TrimEnd('\')
$paths = @($DockerfilePath) + @($IncludePath.Split(',') | ForEach-Object { $_.Trim() })
$files = foreach ($path in $paths) {
    $fullPath = Join-Path $root $path
    if (-not (Test-Path -LiteralPath $fullPath)) {
        throw "Docker build input does not exist: $fullPath"
    }

    $item = Get-Item -LiteralPath $fullPath
    if ($item.PSIsContainer) {
        Get-ChildItem -LiteralPath $fullPath -File -Recurse -Force
    } else {
        $item
    }
}

$manifest = [System.Text.StringBuilder]::new()
foreach ($file in ($files | Sort-Object -Property FullName -Unique)) {
    $relativePath = $file.FullName.Substring($root.Length).TrimStart('\').Replace('\', '/')
    $fileHash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    [void]$manifest.AppendLine("$relativePath`0$fileHash")
}

$sha256 = [System.Security.Cryptography.SHA256]::Create()
try {
    $manifestBytes = [System.Text.Encoding]::UTF8.GetBytes($manifest.ToString())
    [System.BitConverter]::ToString($sha256.ComputeHash($manifestBytes)).Replace('-', '').ToLowerInvariant()
} finally {
    $sha256.Dispose()
}
