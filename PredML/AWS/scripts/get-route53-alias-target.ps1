param(
    [Parameter(Mandatory = $true)][string]$HostedZoneId,
    [Parameter(Mandatory = $true)][string]$RecordName
)

$ErrorActionPreference = "Stop"
$recordSetsJson = & aws route53 list-resource-record-sets --hosted-zone-id $HostedZoneId --output json
if ($LASTEXITCODE -ne 0) {
    throw "Could not read Route 53 records for hosted zone $HostedZoneId."
}

$recordSets = ($recordSetsJson -join [Environment]::NewLine) | ConvertFrom-Json
$recordNameWithDot = "$($RecordName.TrimEnd('.'))."
$aliasRecord = $recordSets.ResourceRecordSets | Where-Object {
    $_.Name -ieq $recordNameWithDot -and $_.Type -eq "A" -and $null -ne $_.AliasTarget
} | Select-Object -First 1

if ($null -eq $aliasRecord) {
    Write-Output "|"
} else {
    Write-Output "$($aliasRecord.AliasTarget.DNSName)|$($aliasRecord.AliasTarget.HostedZoneId)"
}
