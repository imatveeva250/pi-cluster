# 0020: Deny incoming traffic to the apps, except from their known callers

## Status

Accepted (2026-12-15)

## Context

Every pod could open a connection to every other pod. audiobookshelf is public through a Cloudflare tunnel, so a hole in it would have given a direct path to Vaultwarden and Forgejo, which are otherwise only on my tailnet.

k3s enforces NetworkPolicies out of the box. Before writing any, I checked that in a throwaway namespace: with a deny-all policy, a pod from another namespace was refused and the same request went through without it, and a pod with health checks stayed Ready, because the kubelet's checks come from the node and always pass.

[0019](0019-pod-security.md) limits what a pod may do itself. This limits who may reach it.

## Decision

Every app namespace gets two policies, in a `networkpolicy.yaml` next to the app:

- `deny-all-ingress`: no pod in the namespace accepts incoming connections.
- One allow rule, only to the app's own port, only from its real callers:
  - `cluster-status`: the cloudflared pod in the same namespace.
  - `audiobookshelf`: cloudflared and the Tailscale proxies (the `tailscale` namespace).
  - `vaultwarden`, `forgejo`: the Tailscale proxies.
  - `publicendpoint-operator`: Prometheus (the `monitoring` namespace), to the metrics port.

The Tailscale proxies get random labels from the operator, so they are allowed by namespace.

Only incoming traffic. Outgoing traffic stays open.

## Consequences

- A pod in `default` can't reach Vaultwarden anymore; I tested that after the rollout.
- A new caller is refused without any error message, only a timeout. A new app, a new scrape target or a new Ingress needs its allow rule in the same pull request.
- `monitoring`, `tailscale`, `flux-system` and `kube-system` have no policies of mine. Flux ships its own.

## Alternatives considered

- Also deny outgoing traffic. Every pod would need DNS allowed, and the backup jobs R2 and healthchecks.io, whose addresses change. More rules to keep right, for less gain than the incoming side.
- One cluster-wide policy instead of one per namespace. Plain Kubernetes NetworkPolicies only work per namespace; a cluster-wide one would need a different engine.
