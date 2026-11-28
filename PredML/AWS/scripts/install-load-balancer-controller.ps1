param(
    [Parameter(Mandatory = $true)][string]$HelmExe,
    [Parameter(Mandatory = $true)][string]$ClusterName,
    [Parameter(Mandatory = $true)][string]$RoleArn,
    [Parameter(Mandatory = $true)][string]$AwsRegion,
    [Parameter(Mandatory = $true)][string]$VpcId,
    [Parameter(Mandatory = $true)][string]$ChartVersion
)

$ErrorActionPreference = "Stop"

kubectl create serviceaccount aws-load-balancer-controller -n kube-system --dry-run=client -o yaml |
    kubectl apply -f -
if ($LASTEXITCODE -ne 0) {
    throw "Could not create the AWS Load Balancer Controller service account."
}

kubectl annotate serviceaccount aws-load-balancer-controller -n kube-system "eks.amazonaws.com/role-arn=$RoleArn" --overwrite
if ($LASTEXITCODE -ne 0) {
    throw "Could not annotate the controller service account with its IRSA role."
}

& $HelmExe repo add eks https://aws.github.io/eks-charts
if ($LASTEXITCODE -ne 0) {
    throw "Could not add the AWS EKS Helm repository."
}

& $HelmExe repo update
if ($LASTEXITCODE -ne 0) {
    throw "Could not update Helm repositories."
}

& $HelmExe upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller `
    --version $ChartVersion `
    --namespace kube-system `
    --set "clusterName=$ClusterName" `
    --set "region=$AwsRegion" `
    --set "vpcId=$VpcId" `
    --set serviceAccount.create=false `
    --set serviceAccount.name=aws-load-balancer-controller `
    --wait --timeout 10m
if ($LASTEXITCODE -ne 0) {
    throw "AWS Load Balancer Controller Helm install failed."
}

kubectl rollout status deployment/aws-load-balancer-controller -n kube-system --timeout=10m
if ($LASTEXITCODE -ne 0) {
    throw "AWS Load Balancer Controller did not become ready."
}
