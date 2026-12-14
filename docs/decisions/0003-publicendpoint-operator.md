# 0003: PublicEndpoint operator

## Status

Accepted (2026-10-21)

## Context

Two apps are reachable from the internet through Cloudflare tunnels. Nothing in the cluster checked whether they really are reachable from outside: a broken tunnel, DNS record or app would go unnoticed. I also wanted to learn how operators work.

## Decision

- A `PublicEndpoint` custom resource declares a URL to check. My own operator ([repo](https://github.com/imatveeva250/publicendpoint-operator)) checks each one on a schedule and writes the result into the resource's status. Each app declares its endpoint in its own folder, so the check is added and removed with the app, and `kubectl get publicendpoints -A` shows the results.
- The API: group `homelab.matveeva.dev`, version `v1alpha1`, namespaced. The spec has `url`, which must start with `https://` so the operator can't be used to probe internal addresses, and `intervalSeconds`. The API server validates both. Status is a subresource, so the operator writes status without touching spec.
- Python with kopf. A timer looks at each object every 10 seconds and checks it only when `lastChecked` is older than its interval. The decision comes from the object's own state, so a restart loses nothing.
- The CRD and the operator are part of `infrastructure-controllers`. `apps` depends on it, so the CRD exists before any `PublicEndpoint` is applied.
- Its own ServiceAccount with a ClusterRole limited to what it uses: list, watch and patch `publicendpoints`, patch their status, create events, and read CRDs. It cannot read Secrets or list Pods; verified with `kubectl auth can-i`.
- One replica with `strategy: Recreate`, because two copies must never run at the same time. Hardened like cluster-status.
- It reaches the API server by IP, not by DNS name, so it keeps working when cluster DNS is gone.

## Consequences

- Each public endpoint is checked through the same path a visitor uses, including the tunnel.
- If the operator is down, statuses stop updating. `lastChecked` shows how old a result is, and an alert fires when checks go stale.
- Tested against a real DNS outage, after the [2026-11-11 incident](../postmortems/2026-11-11-coredns-memory-pressure.md), by scaling CoreDNS to 0 for 4 minutes. The URL checks failed, as they should, the status updates kept landing, and the checks recovered without restarting the operator.
- kopf adds a finalizer to each object. Deleting a `PublicEndpoint`, or a namespace containing one, waits for the operator. If the operator is gone for good, the finalizer has to be removed by hand.
- One more image to release and keep up to date.

## Alternatives considered

- The Prometheus blackbox exporter. It is the established tool and would do the same job, but its targets live in one central configuration instead of next to each app, and results are only visible through Prometheus.
