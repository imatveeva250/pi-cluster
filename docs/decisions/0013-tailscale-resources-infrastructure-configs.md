# 0013: Tailscale resources through a default ProxyClass, in a separate configs layer

## Status

Accepted (2026-11-18)

## Context

Since [0007](0007-tailscale-operator-flux.md) Flux manages the Tailscale operator, but the operator and its four proxy pods (one per Tailscale Ingress) had no resource requests or limits. Every other pod I control has them, and on a 4 GB node memory is what runs out.

The proxies are not in the chart's templates. The operator creates a StatefulSet for each Ingress and takes the pod settings from a `ProxyClass`, a custom resource whose CRD comes from the chart. So chart values can only set the operator's own resources.

Until then all chart values came from a SOPS-encrypted Secret through `valuesFrom`, because the chart renders the OAuth credentials from values.

## Decision

- The operator's resources are in a plain `values:` block in the HelmRelease. Flux merges `valuesFrom` first and `values` on top, so the OAuth values stay encrypted and the resources stay readable.
- The proxies' resources are in a cluster-scoped `ProxyClass` named `default`. The chart value `proxyConfig.defaultProxyClass` makes the operator use it for every Ingress that has no class of its own.
- The `ProxyClass` lives in a new Flux Kustomization, `infrastructure-configs`, which depends on `infrastructure-controllers`. That one now has `wait: true`, so the CRD exists before anything uses it. Next to the HelmRelease, the `ProxyClass` would fail on a fresh cluster with `no matches for kind "ProxyClass"`. `monitoring-controllers` and `monitoring-configs` are split the same way.
- Requests follow the 7-day p95 of memory use, limits the 7-day peak. The current values are in `release.yaml` and `proxyclass.yaml`.

## Consequences

- Every pod from a manifest or chart I control has requests and limits.
- The operator's settings are in two places: OAuth in the encrypted Secret, everything else in `values:`.
- `apps` depends on `infrastructure-controllers` too, so with `wait: true` the apps wait until the Tailscale operator is healthy. `infrastructure-controllers` takes a little longer to become Ready.
- Setting the default class recreated all four proxies once. Their tailnet names stayed.
- Changing the contents of the default class does not reach the proxies by itself. Their StatefulSets keep the old values until the operator pod is deleted and rebuilds them on startup.

## Alternatives considered

- Resources inside the encrypted values Secret: one source of values, but unreadable without decrypting, and every change is a SOPS edit.
- A `ProxyClass` per Ingress: more control, but four places to keep in sync, and a new Ingress without the label gets no resources.
- The `ProxyClass` in `infrastructure-controllers`: works on the running cluster, fails on a fresh one.
