# ClusterIssuer Helm Chart for Jetstack's cert-manager

[![Lint Code Base](https://github.com/pacroy/cluster-issuer-helm/actions/workflows/linter.yml/badge.svg)](https://github.com/pacroy/cluster-issuer-helm/actions/workflows/linter.yml) [![Test and Publish Chart](https://github.com/pacroy/cluster-issuer-helm/actions/workflows/test-and-publish.yml/badge.svg)](https://github.com/pacroy/cluster-issuer-helm/actions/workflows/test-and-publish.yml)

## Local Installation

```sh
helm upgrade --install <release_name> . --namespace=<namespace> --set email=<your@email.com>
```

## Installation from Repository

```sh
helm repo add pacroy https://pacroy.github.io/helm-repo
helm repo update
helm upgrade --install <release_name> pacroy/cluster-issuer --namespace=<namespace> --set email=<your@email.com> --set class=<nginx or traefik-cert-manager>
```

## ACME challenge solver

The chart defaults to HTTP-01 using the `class` ingress class (`nginx` when
unset). Existing installations continue to use HTTP-01 without any changes.
Set `solver.type` to `dns01` to use DNS-01 instead of HTTP-01. The initial
DNS-01 provider is Azure DNS; other providers and identity methods are not
supported by this chart. The existing `class` value is ignored for DNS-01.

### Azure DNS setup

Install cert-manager and create an Azure service principal with permissions to
manage the public Azure DNS zone, such as **DNS Zone Contributor** scoped to
that zone. The zone must be publicly resolvable by the ACME server, even when
the application origin is private. See the [cert-manager Azure DNS
documentation](https://cert-manager.io/docs/configuration/acme/dns01/azuredns/)
for provider setup and permissions.

Create a Kubernetes Secret containing the service principal's client secret
before installing the chart. The Secret must be in cert-manager's
[cluster-resource namespace](https://cert-manager.io/docs/configuration/#cluster-resource-namespace)
(`cert-manager` by default), which may differ from the Helm release namespace.
For example, using a protected file containing only the client secret:

```sh
kubectl -n cert-manager create secret generic azuredns-config \
  --from-file=client-secret=/secure/path/to/client-secret
```

Use a values file containing only identifiers and the Secret reference:

```yaml
email: youremail@domain.com
solver:
  type: dns01
  dns01:
    provider: azureDNS
    azureDNS:
      subscriptionID: "00000000-0000-0000-0000-000000000001"
      tenantID: "00000000-0000-0000-0000-000000000002"
      clientID: "00000000-0000-0000-0000-000000000003"
      resourceGroupName: dns-resource-group
      hostedZoneName: example.com
      # Optional; omitted uses cert-manager's AzurePublicCloud default.
      environment: AzurePublicCloud
      clientSecretSecretRef:
        name: azuredns-config
        key: client-secret
```

All Azure DNS fields shown are required except `environment`. `name` and `key`
identify the existing Secret and its data key; do not put the client secret in
Helm values. Unsupported DNS provider fields, including literal credential
fields, are rejected.

```sh
helm upgrade --install <release_name> pacroy/cluster-issuer \
  --namespace=<namespace> --values azure-dns-values.yaml
```

cert-manager creates and removes `_acme-challenge` TXT records as it completes
authorizations for issuance and renewal. This chart does not provision the DNS
zone, application DNS records, Azure identity or role assignment, or Secret.

Changing solvers affects subsequent ACME challenges, including renewals; it
does not itself request a new certificate. To return to HTTP-01, remove the
DNS-01 configuration and set `solver.type: http01`. When using Helm's
`--reuse-values`, old DNS settings may remain and cause validation to fail;
use `--reset-values` and supply the desired email and any other required
custom values explicitly.
