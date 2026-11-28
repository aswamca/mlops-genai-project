param(
    [Parameter(Mandatory = $true)][string]$AwsRegion,
    [Parameter(Mandatory = $true)][string]$LoadBalancerDnsName
)

$ErrorActionPreference = "Stop"
$response = aws elbv2 describe-load-balancers --region $AwsRegion --output json
if ($LASTEXITCODE -ne 0) {
    throw "Could not query the ALB hosted-zone ID."
}

$loadBalancers = $response | ConvertFrom-Json
$loadBalancer = $loadBalancers.LoadBalancers |
    Where-Object { $_.DNSName -eq $LoadBalancerDnsName } |
    Select-Object -First 1

if (-not $loadBalancer) {
    throw "No ALB matched DNS name '$LoadBalancerDnsName'."
}

Write-Output $loadBalancer.CanonicalHostedZoneId
