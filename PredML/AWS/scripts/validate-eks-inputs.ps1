$ErrorActionPreference = "Stop"

$publicAccessCidr = $env:PUBLIC_ACCESS_CIDR -replace '\s', ''
$parts = $publicAccessCidr.Split("/")
if ($parts.Length -ne 2 -or $parts[1] -ne "32") {
    throw "PUBLIC_ACCESS_CIDR must be a single IPv4 address ending in /32."
}

$parsed = $null
if (-not [System.Net.IPAddress]::TryParse($parts[0], [ref]$parsed) -or
    $parsed.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) {
    throw "PUBLIC_ACCESS_CIDR must contain a valid IPv4 address."
}

if ($env:APP_HOSTNAME -notmatch '^(?=.{1,253}$)([A-Za-z0-9-]+\.)+[A-Za-z0-9-]+$') {
    throw "APP_HOSTNAME must be a fully qualified DNS hostname without a scheme or path."
}

if ($env:COGNITO_DOMAIN_PREFIX -notmatch '^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$') {
    throw "COGNITO_DOMAIN_PREFIX must contain 1-63 lowercase letters, digits, or internal hyphens."
}

if ($env:ROUTE53_ZONE_ID -notmatch '^Z[A-Z0-9]+$') {
    throw "ROUTE53_ZONE_ID must be the ID of an existing public hosted zone."
}
