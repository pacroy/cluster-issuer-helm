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
    $result = Invoke-Helm -HelmArguments $HelmArguments
    if ($result.ExitCode -ne 0) {
        throw "$Name failed: $($result.Output)"
    }
    if ($Expected -and $result.Output -cne $Expected) {
        throw "$Name produced unexpected output:`n$($result.Output)"
    }
    Write-Information "PASS: $Name" -InformationAction Continue
}

function Assert-Failure {
    param([string] $Name, [string[]] $HelmArguments)
    $result = Invoke-Helm -HelmArguments $HelmArguments
    if ($result.ExitCode -eq 0) {
        throw "$Name unexpectedly succeeded"
    }
    if ($result.Output.Contains('example-raw-secret')) {
        throw "$Name exposed a raw credential in its output"
    }
    Write-Information "PASS: $Name" -InformationAction Continue
}

$httpExpected = (Get-Content (Join-Path $PSScriptRoot 'http01-expected.yaml') -Raw).Replace("`r`n", "`n").Trim()
$dnsExpected = (Get-Content (Join-Path $PSScriptRoot 'dns01-expected.yaml') -Raw).Replace("`r`n", "`n").Trim()

Push-Location $chart
try {
    Assert-Success -Name 'lint HTTP-01' -HelmArguments @('lint', '.', '-f', 'values-test.yaml', '--strict')
    Assert-Success -Name 'lint DNS-01' -HelmArguments @('lint', '.', '-f', 'tests/values-dns01.yaml', '--strict')
    Assert-Success -Name 'default HTTP-01' -HelmArguments @('template', 'test-release', '.', '-f', 'values-test.yaml') -Expected $httpExpected
    Assert-Success -Name 'legacy values without solver' -HelmArguments @('template', 'test-release', '.', '-f', 'values-test.yaml', '--set', 'solver=null') -Expected $httpExpected
    Assert-Success -Name 'custom HTTP-01 class' -HelmArguments @('template', 'test-release', '.', '-f', 'values-test.yaml', '--set', 'class=traefik-cert-manager') -Expected ($httpExpected.Replace('"nginx"', '"traefik-cert-manager"'))
    Assert-Success -Name 'Azure DNS-01' -HelmArguments @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml', '--set', 'class=traefik-cert-manager', '--set', 'solver.dns01.azureDNS.environment=AzurePublicCloud') -Expected $dnsExpected
    Assert-Success -Name 'Azure default environment' -HelmArguments @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml') -Expected ($dnsExpected.Replace("`n          environment: `"AzurePublicCloud`"", ''))

    Assert-Failure -Name 'missing email' -HelmArguments @('template', 'test-release', '.')
    Assert-Failure -Name 'unknown solver' -HelmArguments @('template', 'test-release', '.', '-f', 'values-test.yaml', '--set', 'solver.type=other')
    Assert-Failure -Name 'missing DNS configuration' -HelmArguments @('template', 'test-release', '.', '-f', 'values-test.yaml', '--set', 'solver.type=dns01')
    Assert-Failure -Name 'unknown DNS provider' -HelmArguments @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml', '--set', 'solver.dns01.provider=other')
    foreach ($field in @('subscriptionID', 'tenantID', 'clientID', 'resourceGroupName', 'hostedZoneName', 'clientSecretSecretRef.name')) {
        Assert-Failure -Name "missing Azure field $field" -HelmArguments @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml', '--set', "solver.dns01.azureDNS.$field=")
    }
    Assert-Failure -Name 'missing Secret key' -HelmArguments @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml', '--set', 'solver.dns01.azureDNS.clientSecretSecretRef.key=')
    Assert-Failure -Name 'incompatible DNS settings' -HelmArguments @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml', '--set', 'solver.type=http01')
    Assert-Failure -Name 'incompatible DNS settings without schema' -HelmArguments @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml', '--skip-schema-validation', '--set', 'solver.type=http01')
    Assert-Failure -Name 'raw credentials rejected by schema' -HelmArguments @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml', '--set', 'solver.dns01.azureDNS.clientSecret=example-raw-secret')
    Assert-Failure -Name 'raw credentials rejected without schema' -HelmArguments @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml', '--skip-schema-validation', '--set', 'solver.dns01.azureDNS.clientSecret=example-raw-secret')
    Assert-Failure -Name 'unknown Secret reference field' -HelmArguments @('template', 'test-release', '.', '-f', 'tests/values-dns01.yaml', '--set', 'solver.dns01.azureDNS.clientSecretSecretRef.value=example-raw-secret')
}
finally {
    Pop-Location
}

# The last expected Helm failure must not become the runner's exit code.
$global:LASTEXITCODE = 0
