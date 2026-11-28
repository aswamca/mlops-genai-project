param(
    [Parameter(Mandatory = $true)][string]$ManifestOutput,
    [Parameter(Mandatory = $true)][string]$ApiRoleArn,
    [Parameter(Mandatory = $true)][string]$LbcRoleArn,
    [Parameter(Mandatory = $true)][string]$ApiImageUri,
    [Parameter(Mandatory = $true)][string]$UiImageUri,
    [Parameter(Mandatory = $true)][string]$AwsRegion,
    [Parameter(Mandatory = $true)][string]$S3Bucket,
    [Parameter(Mandatory = $true)][string]$ModelPackageGroupName,
    [Parameter(Mandatory = $true)][string]$CertificateArn,
    [Parameter(Mandatory = $true)][string]$PublicAccessCidr,
    [Parameter(Mandatory = $true)][string]$AppHostname,
    [Parameter(Mandatory = $true)][string]$CognitoUserPoolArn,
    [Parameter(Mandatory = $true)][string]$CognitoClientId,
    [Parameter(Mandatory = $true)][string]$CognitoDomain
)

$ErrorActionPreference = "Stop"
& (Join-Path $PSScriptRoot "render-k8s-manifests.ps1") `
    -OutputDirectory $ManifestOutput `
    -ApiRoleArn $ApiRoleArn `
    -LbcRoleArn $LbcRoleArn `
    -ApiImageUri $ApiImageUri `
    -UiImageUri $UiImageUri `
    -AwsRegion $AwsRegion `
    -S3Bucket $S3Bucket `
    -ModelPackageGroupName $ModelPackageGroupName `
    -CertificateArn $CertificateArn `
    -PublicAccessCidr $PublicAccessCidr `
    -AppHostname $AppHostname `
    -CognitoUserPoolArn $CognitoUserPoolArn `
    -CognitoClientId $CognitoClientId `
    -CognitoDomain $CognitoDomain
if (-not $?) {
    throw "Manifest rendering failed."
}

kubectl apply -f $ManifestOutput
if ($LASTEXITCODE -ne 0) {
    throw "Applying Kubernetes manifests failed."
}

kubectl rollout status deployment/predml-api -n predml --timeout=15m
if ($LASTEXITCODE -ne 0) {
    throw "API deployment did not become ready; inspect pod logs and events."
}

kubectl rollout status deployment/predml-ui -n predml --timeout=10m
if ($LASTEXITCODE -ne 0) {
    throw "UI deployment did not become ready."
}

$deadline = [DateTime]::UtcNow.AddMinutes(15)
$ingressHost = $null
do {
    $json = kubectl get ingress predml-web -n predml -o json 2>$null
    if ($LASTEXITCODE -eq 0) {
        $ingress = $json | ConvertFrom-Json
        if ($ingress.status.loadBalancer.ingress.Count -gt 0) {
            $ingressHost = $ingress.status.loadBalancer.ingress[0].hostname
        }
    }

    if ($ingressHost) {
        break
    }
    Start-Sleep -Seconds 15
} while ([DateTime]::UtcNow -lt $deadline)

if (-not $ingressHost) {
    kubectl describe ingress predml-web -n predml
    throw "ALB was not provisioned within 15 minutes; inspect Ingress events and controller logs."
}

Write-Output $ingressHost
