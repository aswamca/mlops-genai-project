param(
    [Parameter(Mandatory = $true)][string]$AwsRegion,
    [Parameter(Mandatory = $true)][string]$ClusterName,
    [Parameter(Mandatory = $true)][string]$HelmExe
)

$ErrorActionPreference = "Stop"
$describeResult = aws eks describe-cluster --region $AwsRegion --name $ClusterName 2>&1
if ($LASTEXITCODE -ne 0) {
    if ($describeResult -match "ResourceNotFoundException") {
        Write-Output "EKS cluster does not exist; checking for an orphaned application ALB."

        $response = aws elbv2 describe-load-balancers --region $AwsRegion --output json 2>$null
        if ($LASTEXITCODE -ne 0) {
            throw "Could not inspect ALBs after the EKS cluster was not found."
        }

        $loadBalancers = (($response -join [Environment]::NewLine) | ConvertFrom-Json).LoadBalancers
        foreach ($loadBalancer in @($loadBalancers)) {
            $tagsJson = aws elbv2 describe-tags --region $AwsRegion --resource-arns $loadBalancer.LoadBalancerArn --output json 2>$null
            if ($LASTEXITCODE -ne 0 -or -not $tagsJson) {
                continue
            }

            $tagDescriptions = (($tagsJson -join [Environment]::NewLine) | ConvertFrom-Json).TagDescriptions
            $tags = @($tagDescriptions[0].Tags)
            $hasStackTag = $tags | Where-Object {
                $_.Key -eq "ingress.k8s.aws/stack" -and $_.Value -eq "predml/predml-web"
            }
            $hasProjectTag = $tags | Where-Object {
                $_.Key -eq "Project" -and $_.Value -eq "PredML"
            }

            if ($null -ne $hasStackTag -or $null -ne $hasProjectTag) {
                Write-Output "Deleting orphaned application ALB: $($loadBalancer.LoadBalancerArn)"
                aws elbv2 delete-load-balancer --region $AwsRegion --load-balancer-arn $loadBalancer.LoadBalancerArn
                if ($LASTEXITCODE -ne 0) {
                    throw "Could not delete orphaned application ALB: $($loadBalancer.LoadBalancerArn)"
                }
            }
        }

        $deadline = [DateTime]::UtcNow.AddMinutes(15)
        do {
            $stillPresent = $false
            $remainingResponse = aws elbv2 describe-load-balancers --region $AwsRegion --output json 2>$null
            if ($LASTEXITCODE -ne 0) {
                throw "Could not verify orphaned application ALB deletion."
            }

            $remainingLoadBalancers = (($remainingResponse -join [Environment]::NewLine) | ConvertFrom-Json).LoadBalancers
            foreach ($loadBalancer in @($remainingLoadBalancers)) {
                $tagsJson = aws elbv2 describe-tags --region $AwsRegion --resource-arns $loadBalancer.LoadBalancerArn --output json 2>$null
                if ($LASTEXITCODE -ne 0 -or -not $tagsJson) {
                    continue
                }

                $tagDescriptions = (($tagsJson -join [Environment]::NewLine) | ConvertFrom-Json).TagDescriptions
                $tags = @($tagDescriptions[0].Tags)
                $hasStackTag = $tags | Where-Object {
                    $_.Key -eq "ingress.k8s.aws/stack" -and $_.Value -eq "predml/predml-web"
                }
                $hasProjectTag = $tags | Where-Object {
                    $_.Key -eq "Project" -and $_.Value -eq "PredML"
                }

                if ($null -ne $hasStackTag -or $null -ne $hasProjectTag) {
                    $stillPresent = $true
                    break
                }
            }

            if (-not $stillPresent) {
                break
            }
            Start-Sleep -Seconds 15
        } while ([DateTime]::UtcNow -lt $deadline)

        if ($stillPresent) {
            throw "Orphaned application ALB was not deleted within 15 minutes."
        }

        Write-Output "Orphaned application ALB deletion verified."
        exit 0
    }
    throw "Could not verify the EKS cluster state: $describeResult"
}

aws eks update-kubeconfig --region $AwsRegion --name $ClusterName
if ($LASTEXITCODE -ne 0) {
    throw "Could not configure kubectl; refusing to destroy EKS while the Ingress may still own an ALB."
}

$capturedAlbDns = $null
$ingressJson = kubectl get ingress predml-web -n predml -o json 2>$null
if ($LASTEXITCODE -eq 0 -and $ingressJson) {
    $ingress = ($ingressJson -join [Environment]::NewLine) | ConvertFrom-Json
    $loadBalancerStatus = @($ingress.status.loadBalancer.ingress)
    if ($loadBalancerStatus.Count -gt 0) {
        $capturedAlbDns = $loadBalancerStatus[0].hostname
    }
}

if ($capturedAlbDns) {
    Write-Output "Capturing application ALB before Ingress deletion: $capturedAlbDns"
}

kubectl delete ingress predml-web -n predml --ignore-not-found=true --wait=true --timeout=10m
if ($LASTEXITCODE -ne 0) {
    throw "Could not remove the Ingress and wait for ALB cleanup."
}

$deadline = [DateTime]::UtcNow.AddMinutes(15)
do {
    $remainingAlb = $null

    $response = aws elbv2 describe-load-balancers --region $AwsRegion --output json 2>$null
    if ($LASTEXITCODE -eq 0 -and $response) {
        $loadBalancers = (($response -join [Environment]::NewLine) | ConvertFrom-Json).LoadBalancers

        foreach ($loadBalancer in @($loadBalancers)) {
            $matchesCapturedDns = $capturedAlbDns -and $loadBalancer.DNSName -ieq $capturedAlbDns

            $tagsJson = aws elbv2 describe-tags --region $AwsRegion --resource-arns $loadBalancer.LoadBalancerArn --output json 2>$null
            $matchesApplicationTags = $false
            if ($LASTEXITCODE -eq 0 -and $tagsJson) {
                $tagDescriptions = (($tagsJson -join [Environment]::NewLine) | ConvertFrom-Json).TagDescriptions
                $tags = @($tagDescriptions[0].Tags)

                $hasStackTag = $tags | Where-Object {
                    $_.Key -eq "ingress.k8s.aws/stack" -and $_.Value -eq "predml/predml-web"
                }
                $hasClusterTag = $tags | Where-Object {
                    $_.Key -eq "kubernetes.io/cluster/$ClusterName" -and $_.Value -in @("owned", "shared")
                }
                $matchesApplicationTags = $null -ne $hasStackTag -or $null -ne $hasClusterTag
            }

            if ($matchesCapturedDns -or $matchesApplicationTags) {
                $remainingAlb = $loadBalancer
                break
            }
        }
    }

    if (-not $remainingAlb) {
        break
    }

    Write-Output "Waiting for application ALB to be deleted: $($remainingAlb.DNSName)"
    Start-Sleep -Seconds 15
} while ([DateTime]::UtcNow -lt $deadline)

if ($remainingAlb) {
    throw "Application ALB was not deleted within 15 minutes: $($remainingAlb.LoadBalancerArn). Refusing to continue teardown."
}

Write-Output "Application ALB deletion verified."

& $HelmExe uninstall aws-load-balancer-controller -n kube-system --ignore-not-found
if ($LASTEXITCODE -ne 0) {
    throw "Could not remove AWS Load Balancer Controller."
}
