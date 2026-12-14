# 0002: Cluster status page

## Status

Accepted (2026-10-21)

## Context

I wanted a public page that shows the cluster is running, readable without access to the tailnet. Grafana and Prometheus stay private.

## Decision

- My own small app (Python, FastAPI) in its own repository, [`cluster-status`](https://github.com/imatveeva250/cluster-status). It only sends HTTP requests to the Prometheus that already runs: no ServiceAccount, no RBAC, no PVC.
- Fixed queries and aggregated numbers. The backend runs a fixed set of PromQL queries and returns memory, CPU and disk usage, running pods, node uptime, and how many public endpoints are up. Visitors can't send their own queries, and no pod names or namespaces are exposed. Results are cached for 15 seconds, so traffic can't load Prometheus.
- The image is built by GitHub Actions on an arm64 runner when I push a version tag, and published to GHCR with version tags only, no `latest`. This repository pins an exact tag.
- Public through its own Cloudflare tunnel, like audiobookshelf: a cloudflared Deployment in the app's namespace, with credentials in a SOPS-encrypted Secret. No open ports on the home network. One replica, because on a single node a second one costs memory and doesn't survive a node failure.
- Runs as UID 10001, which matches no user on the node, with `runAsNonRoot`, a read-only root filesystem, no privilege escalation and no capabilities. The probes use `/healthz`, which does not depend on Prometheus.

## Consequences

- The page is public at `status.matveeva.dev`.
- If Prometheus is unavailable, the page stays up and says that no reading is available.
- Each release takes two steps: a tag in the app's repository, and an image tag change in this one.
- One more tunnel credential to keep in SOPS.

## Alternatives considered

- An existing showcase dashboard. The ones I looked at were built for other clusters, depended on a different monitoring stack, or needed cluster-wide read access to the Kubernetes API.
- One shared tunnel for all public apps. It uses less memory, but shares one credential across apps and means changing the audiobookshelf setup.
