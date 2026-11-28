param(
    [Parameter(Mandatory = $true)][string]$OutputDirectory,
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
$templateRoot = Join-Path $PSScriptRoot "..\k8s"
$utf8WithoutBom = New-Object System.Text.UTF8Encoding($false)
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null

$replacements = @{
    "__API_ROLE_ARN__" = $ApiRoleArn
    "__LBC_ROLE_ARN__" = $LbcRoleArn
    "__API_IMAGE_URI__" = $ApiImageUri
    "__UI_IMAGE_URI__" = $UiImageUri
    "__AWS_REGION__" = $AwsRegion
    "__S3_BUCKET__" = $S3Bucket
    "__MODEL_PACKAGE_GROUP_NAME__" = $ModelPackageGroupName
    "__CERTIFICATE_ARN__" = $CertificateArn
    "__PUBLIC_ACCESS_CIDR__" = $PublicAccessCidr
    "__APP_HOSTNAME__" = $AppHostname
    "__COGNITO_USER_POOL_ARN__" = $CognitoUserPoolArn
    "__COGNITO_CLIENT_ID__" = $CognitoClientId
    "__COGNITO_DOMAIN__" = $CognitoDomain
}

Get-ChildItem -LiteralPath $templateRoot -Filter "*.yaml*" -File | ForEach-Object {
    $content = [System.IO.File]::ReadAllText($_.FullName)
    foreach ($placeholder in $replacements.Keys) {
        $content = $content.Replace($placeholder, $replacements[$placeholder])
    }

    if ($content -match "__[A-Z0-9_]+__") {
        throw "Unresolved placeholder found in $($_.Name)."
    }

    $outputName = [System.IO.Path]::GetFileName($_.Name) -replace '\.tmpl$', ''
    $destination = Join-Path $OutputDirectory $outputName
    [System.IO.File]::WriteAllText($destination, $content, $utf8WithoutBom)
}
