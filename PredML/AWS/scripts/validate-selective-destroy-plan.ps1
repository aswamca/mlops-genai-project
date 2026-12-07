param(
    [Parameter(Mandatory = $true)][string]$PlanPath
)

$ErrorActionPreference = "Stop"
$planOutput = & terraform show -json $PlanPath
if ($LASTEXITCODE -ne 0) {
    throw "Could not read the selective Terraform destroy plan."
}

$plan = ($planOutput -join [Environment]::NewLine) | ConvertFrom-Json
$allowedAddresses = @(
    "module.eks[0].aws_eks_cluster.this",
    "module.eks[0].aws_eks_access_entry.console_view",
    "module.eks[0].aws_eks_access_policy_association.console_view",
    "module.eks[0].aws_eks_node_group.this",
    "module.eks[0].aws_iam_openid_connect_provider.this",
    "module.iam_irsa[0].aws_iam_policy.load_balancer_controller",
    "module.iam_irsa[0].aws_iam_role.api",
    "module.iam_irsa[0].aws_iam_role.load_balancer_controller",
    "module.iam_irsa[0].aws_iam_role_policy.api",
    "module.iam_irsa[0].aws_iam_role_policy_attachment.load_balancer_controller",
    "module.networking.aws_nat_gateway.this[0]",
    "module.networking.aws_eip.nat[0]"
)
$changes = @(
    $plan.resource_changes | Where-Object {
        $actions = @($_.change.actions)
        -not ($actions.Count -eq 1 -and $actions[0] -in @("no-op", "read"))
    }
)

if ($changes.Count -eq 0) {
    throw "The selective destroy plan contains no resource deletions."
}

$deletions = @($changes | Where-Object { $_.change.actions -contains "delete" })
if ($deletions.Count -eq 0) {
    throw "The selective plan contains no resource deletions."
}

$unexpectedChanges = @(
    $changes | Where-Object {
        $actions = @($_.change.actions)
        $isAllowedDelete = $actions.Count -eq 1 -and
            $actions[0] -eq "delete" -and
            $_.address -in $allowedAddresses
        $isAllowedRouteUpdate = $actions.Count -eq 1 -and
            $actions[0] -eq "update" -and
            $_.address -eq "module.networking.aws_route_table.private"
        -not ($isAllowedDelete -or $isAllowedRouteUpdate)
    }
)
if ($unexpectedChanges.Count -gt 0) {
    $addresses = ($unexpectedChanges | ForEach-Object { $_.address }) -join ", "
    throw "Selective destroy plan contains out-of-scope changes: $addresses. Nothing was cleaned up or applied."
}

Write-Output "Selective destroy plan verified:"
$changes | ForEach-Object { Write-Output "  $($_.address)" }
