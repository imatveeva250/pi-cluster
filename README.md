# pi-cluster

My homelab: a single-node Kubernetes cluster (k3s) on a Raspberry Pi with 4 GB of RAM.
Everything that runs on it comes from this repository through Flux. I try to run it the way
I'd want a real cluster to be run: secrets encrypted in Git, alerts on my phone, updates as
pull requests I actually review, and every decision and incident written down.

You can see it running at [status.matveeva.dev](https://status.matveeva.dev).

[![check](https://github.com/imatveeva250/pi-cluster/actions/workflows/check.yaml/badge.svg)](https://github.com/imatveeva250/pi-cluster/actions/workflows/check.yaml)

## How this started

I started in July by deploying a few apps and breaking a lot of things along the way (the
early commit history shows it). After a break I picked it up again in October with a
different goal: run it properly and document everything that is happening with my cluster, with my explanation. This approach helped me to notice the same week how the node's disk was filled up with old images, and to find out that Grafana rollout had been stuck for 71 days without anyone noticing. That's why I decided to implement alerting and documentation, so I would be able to catch such issues early before they become problems.

## How it fits together

```mermaid
flowchart LR
    subgraph github[GitHub]
        repo[pi-cluster repo]
        renovate[Renovate on GitHub Actions]
        renovate_prs[Renovate pull requests]
    end

    subgraph cluster[k3s on veneticapi]
        flux[Flux]
        apps[Apps]
        ts[Tailscale operator and proxies]
        cfd[cloudflared tunnels]
        prom[Prometheus and Alertmanager]
        pe[PublicEndpoint operator]
    end

    repo -->|pulls and applies| flux
    flux --> apps
    flux --> ts
    flux --> cfd
    flux --> prom
    renovate -->|opens| renovate_prs
    renovate_prs -->|merged after a green check| repo

    internet((Internet)) --> cf[Cloudflare edge] --> cfd --> apps
    tailnet((Own devices on the tailnet)) --> ts --> apps

    pe -->|checks public URLs through Cloudflare| cf
    pe -->|metrics| prom
    prom -->|alerts| telegram[Telegram]
    prom -->|Watchdog ping| hc[healthchecks.io]
    hc -->|when the pings stop| telegram
```

Nothing on the node listens on ports 80 or 443. Public apps go out through Cloudflare
tunnels, and private apps are only reachable from my own devices on the tailnet, through the
Tailscale operator.

## What runs on it

- cluster-status, the public status page. It's my own small app
  ([repo](https://github.com/imatveeva250/cluster-status)) and only asks Prometheus for a few
  fixed numbers.
- audiobookshelf, an audiobook server. Public through a tunnel, and also on the tailnet.
- Vaultwarden, my password manager. Tailnet only.
- Forgejo, a Git server. Tailnet only. It holds a mirror of this repository, pulled from
  GitHub every 8 hours, and I keep it as a stateful app to practise upgrades on
  ([0001](docs/decisions/0001-forgejo-setup.md)).
- Grafana, for dashboards. Tailnet only.

Underneath: k3s with Traefik, ServiceLB and its built-in Helm controller turned off, Flux,
SOPS with age for secrets, the Tailscale operator for private access, cloudflared for public
access, kube-prometheus-stack for monitoring, and Renovate for dependency updates.

There's also the PublicEndpoint operator, which checks from inside the cluster that my
public URLs work from the outside. I wrote it mostly to learn how operators work (custom
resources, a reconcile loop, scoped RBAC); the blackbox exporter would do the same job.
More about that in [its repo](https://github.com/imatveeva250/publicendpoint-operator) and
[0003](docs/decisions/0003-publicendpoint-operator.md).

## How I run it

Nothing in the cluster is installed by hand anymore, Flux applies everything from this repo.

Every app has probes and memory limits, and so does the monitoring stack. I set them from at
least a week of Prometheus data, not guesses. There are no CPU limits on purpose - the CPU is mostly idle, and limits would only throttle apps during short bursts. Memory is what runs out on this node, so that's where the limits are present in every app.

Alerts go to a Telegram bot. They repeat while a problem lasts, and I get a message when it's
resolved. Most of the rules come with kube-prometheus-stack; I added my own only for the gaps,
like swap, my public endpoints and Flux objects that stop being Ready. If the whole cluster
goes quiet, healthchecks.io notices and tells me from outside.

Vaultwarden is backed up every night to Cloudflare R2 with restic, encrypted before it leaves
the Pi. I didn't want to trust a backup I had never restored, so every Sunday a job restores
the newest snapshot into a scratch volume and checks that the database is intact and not
empty, without touching the app. If that fails, or doesn't run, I get an alert. Before that I
also deleted the PVC on purpose once and brought it back
([runbook](docs/runbooks/restore-a-pvc.md)). The first try failed, and the runbook now has the
checks that would have stopped me.

My mistakes in YAML (a missing dash, a wrong file name) used to show up only when Flux failed on the live cluster. Now a small script lints every path Flux applies, builds it and checks it against the Kubernetes schemas, custom resources included. It also fails when a secret file was never encrypted, or holds a value that isn't encrypted. I run it before pushing, and GitHub Actions runs it on every pull request. `main` only accepts changes through a pull request with a green check, because whatever gets merged, Flux applies.

Renovate opens a pull request for every new image or chart version. I read them before
merging, and for bigger Helm chart upgrades I render the old and the new chart with my own
values and compare the output first. Renovate itself runs on GitHub Actions, not on the Pi,
so it keeps working when the cluster has a problem and doesn't use the node's memory.

The node's own settings (k3s config, nightly Debian updates) are in this repo too, under
`node/`, and a runbook installs them and checks the node against Git.

When something goes wrong, I write a postmortem. When I make a decision that matters, I
write it down as an ADR.

## Repository layout

| Path | What's in it |
|---|---|
| `clusters/staging` | Where Flux starts: the Kustomizations below, and Flux itself |
| `infrastructure/controllers` | The PublicEndpoint operator and the Tailscale operator |
| `infrastructure/configs` | Objects that use the controllers' CRDs |
| `monitoring/controllers` | The kube-prometheus-stack HelmRelease and its secrets |
| `monitoring/configs` | My own alert rules |
| `apps/base` | The base manifests for each app |
| `apps/staging` | Per app: ingress, tunnel, public endpoint check, backup jobs, secrets |
| `node` | The node's own settings, each file at its path under `/`; not applied by Flux |
| `scripts/check.sh` | The checks CI runs; I run them before pushing too |
| `docs` | Decisions, postmortems and runbooks |

The folders are called `staging` because I started from the Flux example layout. There is
only one cluster, and this is it.

Flux applies it as five Kustomizations:

| Kustomization | Path | Depends on |
|---|---|---|
| `infrastructure-controllers` | `infrastructure/controllers/staging` | |
| `infrastructure-configs` | `infrastructure/configs/staging` | `infrastructure-controllers` |
| `apps` | `apps/staging` | `infrastructure-controllers` |
| `monitoring-controllers` | `monitoring/controllers/staging` | |
| `monitoring-configs` | `monitoring/configs/staging` | `monitoring-controllers` |

## Decisions

- [0001](docs/decisions/0001-forgejo-setup.md) Forgejo setup
- [0002](docs/decisions/0002-cluster-status.md) Cluster status page
- [0003](docs/decisions/0003-publicendpoint-operator.md) PublicEndpoint operator
- [0004](docs/decisions/0004-disable-traefik-servicelb.md) Disable Traefik, ServiceLB and the k3s Helm controller
- [0005](docs/decisions/0005-alerting-telegram.md) Alert delivery through Telegram
- [0006](docs/decisions/0006-flux-alerts-kube-state-metrics.md) Flux resource alerts through kube-state-metrics
- [0007](docs/decisions/0007-tailscale-operator-flux.md) Manage the Tailscale operator with Flux
- [0008](docs/decisions/0008-backups-restic-r2.md) Backups with restic to Cloudflare R2
- [0009](docs/decisions/0009-ci-github-actions.md) Repository checks with GitHub Actions
- [0010](docs/decisions/0010-node-memory-reservations.md) Reserve node memory and evict before the node starves
- [0011](docs/decisions/0011-renovate-fine-grained-token.md) A fine-grained GitHub token for Renovate
- [0012](docs/decisions/0012-unattended-upgrades.md) Automatic Debian updates on the node, reboots stay manual
- [0013](docs/decisions/0013-tailscale-resources-infrastructure-configs.md) Tailscale resources through a default ProxyClass, in a separate configs layer
- [0014](docs/decisions/0014-weekly-restore-check.md) A weekly restore check for the backups
- [0015](docs/decisions/0015-renovate-on-github-actions.md) Run Renovate on GitHub Actions instead of in the cluster
- [0016](docs/decisions/0016-no-flux-image-automation.md) No Flux image automation (rejected)
- [0017](docs/decisions/0017-node-config-in-git.md) The node's own configuration in Git
- [0018](docs/decisions/0018-renovate-automerge.md) Renovate merges small updates by itself
- [0019](docs/decisions/0019-pod-security.md) Pod Security Standards on every app namespace
- [0020](docs/decisions/0020-network-policies.md) Deny incoming traffic to the apps, except from their known callers
- [0021](docs/decisions/0021-chart-upgrades-in-steps.md) Upgrade kube-prometheus-stack in steps, with a render diff first

## Postmortems

- [2026-10-22](docs/postmortems/2026-10-22-renovate-images.md) Node disk filled by unpinned Renovate images
- [2026-10-22](docs/postmortems/2026-10-22-grafana-stuck-rollout.md) Grafana rollout stuck for 71 days on a missing Secret key
- [2026-10-28](docs/postmortems/2026-10-28-security-advisories.md) Two security advisories in one week: eMudhra CA keys and Tailworm
- [2026-11-04](docs/postmortems/2026-11-04-github-outage.md) Flux could not fetch from GitHub during a GitHub outage
- [2026-11-11](docs/postmortems/2026-11-11-coredns-memory-pressure.md) CoreDNS restarted and the node went NotReady under memory pressure
- [2026-12-24](docs/postmortems/2026-12-24-tailscale-key-expiry.md) Cluster DNS failed for 25 hours after the node's Tailscale key expired

## Runbooks

- [Patch the node](docs/runbooks/patch-the-node.md): install OS updates and reboot the node
- [Set up the node](docs/runbooks/set-up-the-node.md): bring a fresh install to the node's settings, or check the running node against Git
- [Restore a PVC](docs/runbooks/restore-a-pvc.md): a PVC is deleted or its data is broken

## License

MIT, see [LICENSE](LICENSE).
