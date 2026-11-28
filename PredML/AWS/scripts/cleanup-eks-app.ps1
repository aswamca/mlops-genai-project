param(
    [Parameter(Mandatory = $true)][string]$AwsRegion,
    [Parameter(Mandatory = $true)][string]$ClusterName,
    [Parameter(Mandatory = $true)][string]$HelmExe
)

$ErrorActionPreference = "Stop"
$describeResult = aws eks describe-cluster --region $AwsRegion --name $ClusterName 2>&1
if ($LASTEXITCODE -ne 0) {
    if ($describeResult -match "ResourceNotFoundException") {
        Write-Output "EKS cluster does not exist; Terraform destroy will handle its resources."
        exit 0
    }
    throw "Could not verify the EKS cluster state: $describeResult"
}

aws eks update-kubeconfig --region $AwsRegion --name $ClusterName
if ($LASTEXITCODE -ne 0) {
    throw "Could not configure kubectl; refusing to destroy EKS while the Ingress may still own an ALB."
}

kubectl delete ingress predml-web -n predml --ignore-not-found=true --wait=true --timeout=10m
if ($LASTEXITCODE -ne 0) {
    throw "Could not remove the Ingress and wait for ALB cleanup."
}

& $HelmExe uninstall aws-load-balancer-controller -n kube-system --ignore-not-found
if ($LASTEXITCODE -ne 0) {
    throw "Could not remove AWS Load Balancer Controller."
}
