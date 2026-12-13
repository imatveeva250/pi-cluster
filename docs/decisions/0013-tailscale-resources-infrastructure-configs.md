# 0013: Tailscale resources through a default ProxyClass, in a separate configs layer

## Status

Accepted (2026-11-18)

## Context

Since [0007](0007-tailscale-operator-flux.md) Flux manages the Tailscale operator, but the operator and its four proxy pods (one per Tailscale Ingress: audiobookshelf, Forgejo, Grafana, Vaultwarden) had no resource requests or limits. Every other pod I control has them since step 2 of the roadmap. On a 4 GB node, pods without requests are the ones the scheduler and the eviction logic know least about.

Measured over 7 days before the change: the operator peaked at 58 MiB (37 MiB normally), the proxies at 42 MiB (21 to 23 MiB normally).

The proxies are not in the chart's templates. The operator creates a StatefulSet for each Ingress, so their pod settings can't be set with chart values. The operator reads them from a `ProxyClass`, a custom resource whose CRD comes from the chart.

The HelmRelease had no `values:` block: all values came from the SOPS-encrypted Secret through `valuesFrom`, because the chart renders the OAuth credentials from values.

## Decision

- **Operator resources in a plain `values:` block** in the HelmRelease (`operatorConfig.resources`): requests 10m CPU and 64Mi memory, limit 128Mi. Flux merges `valuesFrom` first and `values` on top, so the OAuth values stay encrypted and the resources stay readable in Git. Resources are not secrets.
- **Proxy resources in a cluster-scoped `ProxyClass` named `default`**: requests 10m CPU and 32Mi memory, limit 128Mi (generous on purpose: 84 MiB was seen once in October). The chart value `proxyConfig.defaultProxyClass: default` makes the operator use it for every Ingress without a class of its own, so new Tailscale Ingresses get resources without extra configuration.
- **A new Flux Kustomization, `infrastructure-configs`**, for objects that use CRDs installed by `infrastructure-controllers`. It `dependsOn` `infrastructure-controllers`, which now has `wait: true`, so it is only Ready when its HelmReleases are healthy and the CRDs exist. This is the same split as `monitoring-controllers` and `monitoring-configs`. If the `ProxyClass` sat next to the HelmRelease, a rebuild from scratch would apply it before Helm installed the CRD, and the whole Kustomization would fail with `no matches for kind "ProxyClass"`.
- **Two pull requests, in order**: first the `ProxyClass` (it existed, nothing used it, nothing restarted), then the default class in the chart values. The other way round, the operator would have pointed the proxies at a class that didn't exist yet.

## Consequences

- Every pod from a manifest or chart I control now has requests and limits.
- Setting the default class restarted all four proxies once (a few seconds without tailnet access per app). Their tailnet names stayed the same.
- `apps` already `dependsOn` `infrastructure-controllers`. With `wait: true` the apps now also wait until the Tailscale operator is healthy, which helps the rebuild drill: the Tailscale Ingresses have something to serve them.
- `infrastructure-controllers` takes a little longer to become Ready, because Flux now checks the health of its objects instead of only applying them.
- The operator's settings are in two places: OAuth in the encrypted Secret, everything else in `values:`.
- Before each change I rendered the chart with the old and new values and compared them. The render doesn't need the OAuth values: they are the same on both sides, so the diff only shows the change.
- Measured again on 5 December 2026: the operator's 7-day peak was 56 MiB, above its 48Mi request. A pod above its request is among the first the kubelet evicts under memory pressure, and Renovate (the intended first victim) only runs a few minutes every six hours. The operator request was raised to 64Mi. Since 2026-12-06 Renovate no longer runs on the node ([0015](0015-renovate-on-github-actions.md)).
- Since chart 1.106.4 (2026-12-06) each proxy has its own ServiceAccount and Role, instead of one shared `proxies` account whose Role could read every Secret in the namespace. Checked with `kubectl auth can-i` as the Vaultwarden proxy: before the upgrade the shared account could read `operator-oauth`; afterwards the proxy can read its own state Secret, but not `operator-oauth` and not another proxy's state. The default ProxyClass and the operator values needed no change.
- Measured again on 13 December 2026, after a week on 1.106.4: the proxies' 7-day p95 was 25 to 36 MiB (peaks 26 to 42), and two of the four had a p95 above their 32Mi request. The proxy request was raised to 48Mi; the limit stays at 128Mi. Requests follow the 7-day p95, limits the 7-day peak. Changing the default ProxyClass didn't update the proxies by itself: their StatefulSets kept the old request until the operator pod was deleted and, on startup, rebuilt them.
- Alternatives considered:
  - **Resources inside the encrypted values Secret.** One values source, but nobody can read the resources without decrypting, and every change is a SOPS edit.
  - **A `ProxyClass` set per Ingress** (`tailscale.com/proxy-class` label). More control per app, but four places to keep in sync, and a new Ingress without the label gets no resources.
  - **The `ProxyClass` in `infrastructure-controllers`.** Works on the running cluster, fails on a fresh one (see above).
