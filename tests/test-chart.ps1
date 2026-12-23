$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$helm = if ($env:HELM) { $env:HELM } else { 'helm' }
$chart = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

function Invoke-Helm {
    param([string[]] $HelmArguments)
    $output = (& $helm @HelmArguments 2>&1 | Out-String).Replace("`r`n", "`n").Trim()
    return @{ Output = $output; ExitCode = $LASTEXITCODE }
}

function Assert-Success {
    param([string] $Name, [string[]] $HelmArguments, [string] $Expected = '')
    $result = Invoke-Helm $HelmArguments
    if ($result.ExitCode -ne 0) {
        throw "$Name failed: $($result.Output)"
    }
    if ($Expected -and $result.Output -cne $Expected) {
        throw "$Name produced unexpected output:`n$($result.Output)"
    }
    Write-Host "PASS: $Name"
}

function Assert-Failure {
    param([string] $Name, [string[]] $HelmArguments)
    $result = Invoke-Helm $HelmArguments
    if ($result.ExitCode -eq 0) {
        throw "$Name unexpectedly succeeded"
    }
    if ($result.Output.Contains('example-raw-secret')) {
        throw "$Name exposed a raw credential in its output"
    }
    Write-Host "PASS: $Name"
}

$httpExpected = (Get-Content (Join-Path $PSScriptRoot 'http01-expected.yaml') -Raw).Replace("`r`n", "`n").Trim()
$dnsExpected = (Get-Content (Join-Path $PSScriptRoot 'dns01-expected.yaml') -Raw).Replace("`r`n", "`n").Trim()

Push-Location $chart
try {
    Assert-Success 'lint HTTP-01' @('lint', '.', '-f', 'values-test.yaml', '--strict')
    Assert-Success 'lint DNS-01' @('lint', '.', '-f', 'tests/values-dns01.yaml', '--strict')
    Assert-Success 'default HTTP-01' @('template', 'test-release', '.', '-f', 'values-test.yaml') $httpExpected
    Assert-Success 'legacy values without solver' @('template', 'test-release', '.', '-f', 'values-test.yaml', '--set', 'solver=null') $httpExpected
    Assert-Success 'custom HTTP-01 class' @('template', 'test-release', '.', '-f', 'values-test.yaml', '--set', 'class=traefik-cert-manager') ($httpExpected.Replace('"nginx"', '"traefik-cert-manager"'))
    Assert-Success 'Azure DNS-01' @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml', '--set', 'class=traefik-cert-manager', '--set', 'solver.dns01.azureDNS.environment=AzurePublicCloud') $dnsExpected
    Assert-Success 'Azure default environment' @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml') ($dnsExpected.Replace("`n          environment: `"AzurePublicCloud`"", ''))

    Assert-Failure 'missing email' @('template', 'test-release', '.')
    Assert-Failure 'unknown solver' @('template', 'test-release', '.', '-f', 'values-test.yaml', '--set', 'solver.type=other')
    Assert-Failure 'missing DNS configuration' @('template', 'test-release', '.', '-f', 'values-test.yaml', '--set', 'solver.type=dns01')
    Assert-Failure 'unknown DNS provider' @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml', '--set', 'solver.dns01.provider=other')
    foreach ($field in @('subscriptionID', 'tenantID', 'clientID', 'resourceGroupName', 'hostedZoneName', 'clientSecretSecretRef.name')) {
        Assert-Failure "missing Azure field $field" @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml', '--set', "solver.dns01.azureDNS.$field=")
    }
    Assert-Failure 'missing Secret key' @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml', '--set', 'solver.dns01.azureDNS.clientSecretSecretRef.key=')
    Assert-Failure 'incompatible DNS settings' @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml', '--set', 'solver.type=http01')
    Assert-Failure 'incompatible DNS settings without schema' @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml', '--skip-schema-validation', '--set', 'solver.type=http01')
    Assert-Failure 'raw credentials rejected by schema' @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml', '--set', 'solver.dns01.azureDNS.clientSecret=example-raw-secret')
    Assert-Failure 'raw credentials rejected without schema' @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml', '--skip-schema-validation', '--set', 'solver.dns01.azureDNS.clientSecret=example-raw-secret')
    Assert-Failure 'unknown Secret reference field' @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml', '--set', 'solver.dns01.azureDNS.clientSecretSecretRef.value=example-raw-secret')
}
finally {
    Pop-Location
}
