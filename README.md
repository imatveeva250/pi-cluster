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
    renovate_prs -->|reviewed and merged| repo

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
- Forgejo, a Git server. Tailnet only. It has no repositories: CI runs on GitHub Actions
  instead ([0009](docs/decisions/0009-ci-github-actions.md)), because a runner needs memory
  this node doesn't have. I keep it as a stateful app to practise upgrades on; it gets a
  backup as soon as it holds something ([0008](docs/decisions/0008-backups-restic-r2.md)).
- Grafana, for dashboards. Tailnet only.

The platform underneath: k3s with Traefik, ServiceLB and its built-in Helm controller turned
off ([0004](docs/decisions/0004-disable-traefik-servicelb.md)), Flux, SOPS with age for
secrets, the Tailscale operator for private access
([0007](docs/decisions/0007-tailscale-operator-flux.md)), cloudflared for public access,
kube-prometheus-stack for monitoring, and Renovate for dependency updates.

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
resolved ([0005](docs/decisions/0005-alerting-telegram.md)). Most of the rules come with
kube-prometheus-stack; I added my own only for the gaps, like swap, my public endpoints and
Flux objects that stop being Ready ([0006](docs/decisions/0006-flux-alerts-kube-state-metrics.md)).
If the whole cluster goes quiet, healthchecks.io notices and tells me
from outside.

If GitHub is down, the cluster keeps running the last revision Flux fetched; only changes
wait until it's back ([2026-11-04](docs/postmortems/2026-11-04-github-outage.md)).

Vaultwarden is backed up every night to Cloudflare R2 with restic, encrypted before it leaves
the Pi ([0008](docs/decisions/0008-backups-restic-r2.md)). A backup I never restored is only a hope, so
every Sunday a job restores the newest snapshot into a scratch volume and checks that the
database is intact and not empty, without touching the app
([0014](docs/decisions/0014-weekly-restore-check.md)). If that fails, or doesn't run, I get an
alert. Before that I also deleted the PVC on purpose once and brought it back
([runbook](docs/runbooks/restore-a-pvc.md)). The first try failed, and the runbook now has the
checks that would have stopped me.

My mistakes in YAML (a missing dash, a wrong file name) used to show up only when Flux failed on the live cluster. Now a small script lints every path Flux applies, builds it and checks it against the Kubernetes schemas, custom resources included. It also fails when a secret file was never encrypted, or holds a value that isn't encrypted. I run it before pushing, and GitHub Actions runs it on every pull request. `main` only accepts changes through a pull request with a green check, because in GitOps merging is deploying ([0009](docs/decisions/0009-ci-github-actions.md)).

Renovate opens a pull request for every new image or chart version. I read them before
merging, and for bigger Helm chart upgrades I render the old and the new chart with my own
values and compare the output first. Renovate itself runs on GitHub Actions every six hours,
not on the Pi: it changes the cluster, so it shouldn't depend on it
([0015](docs/decisions/0015-renovate-on-github-actions.md)).

When something goes wrong, I write a postmortem. When I make a decision that matters, I
write it down as an ADR. When a security advisory comes out, I check whether it affects me
and record what I did in the table at the end.

## Repository layout

| Path | What's in it |
|---|---|
| `clusters/staging` | Where Flux starts: the Kustomizations below, and Flux itself (`flux-system`) |
| `infrastructure/controllers` | The PublicEndpoint operator and the Tailscale operator |
| `infrastructure/configs` | Objects that use the controllers' CRDs: the default Tailscale ProxyClass |
| `monitoring/controllers` | The kube-prometheus-stack HelmRelease and its secrets |
| `monitoring/configs` | My own alert rules |
| `apps/base` | The base manifests for each app |
| `apps/staging` | Per app: ingress, tunnel, public endpoint check, backup and restore check CronJobs, secrets |
| `docs/decisions` | Architecture decision records |
| `docs/postmortems` | Incident write-ups |
| `docs/runbooks` | Step-by-step procedures I have tested |
| `node` | The node's own settings (k3s config, apt and systemd drop-ins), each at its path under `/`; installed with a runbook, not by Flux |
| `scripts/check.sh` | The checks CI runs on every push; I run them before pushing too |
| `.github/workflows` | GitHub Actions: `check.yaml` runs `scripts/check.sh`, `renovate.yaml` runs Renovate |
| `renovate.json` | Renovate settings |

The folders are called `staging` because I started from the Flux example layout. There is
only one cluster, and this is it.

Flux applies it as five Kustomizations, in this order:

| Kustomization | Path | Depends on |
|---|---|---|
| `infrastructure-controllers` | `infrastructure/controllers/staging` | (waits until its objects are ready) |
| `infrastructure-configs` | `infrastructure/configs/staging` | `infrastructure-controllers` |
| `apps` | `apps/staging` | `infrastructure-controllers` |
| `monitoring-controllers` | `monitoring/controllers/staging` | (waits until its HelmRelease is ready) |
| `monitoring-configs` | `monitoring/configs/staging` | `monitoring-controllers` |

## Decisions

| # | Decision | Summary |
|---|---|---|
| [0001](docs/decisions/0001-forgejo-setup.md) | Forgejo setup | 15 LTS, Tailscale only, rootless image, SQLite |
| [0002](docs/decisions/0002-cluster-status.md) | Cluster status page | Own app, fixed Prometheus queries, arm64 image via GitHub Actions, public through its own tunnel |
| [0003](docs/decisions/0003-publicendpoint-operator.md) | PublicEndpoint operator | Own CRD and kopf operator, scoped RBAC, endpoints declared per app |
| [0004](docs/decisions/0004-disable-traefik-servicelb.md) | Disable Traefik, ServiceLB and the k3s Helm controller | No ingress controller on the node; all k3s settings in `config.yaml` |
| [0005](docs/decisions/0005-alerting-telegram.md) | Alert delivery through Telegram | Telegram bot, token via SOPS file; Watchdog to healthchecks.io as a dead man's switch |
| [0006](docs/decisions/0006-flux-alerts-kube-state-metrics.md) | Flux resource alerts through kube-state-metrics | Flux `Ready` conditions as metrics, alert after 15 minutes not Ready |
| [0007](docs/decisions/0007-tailscale-operator-flux.md) | Manage the Tailscale operator with Flux | Hand-installed release adopted without proxy restarts; OAuth values from SOPS through `valuesFrom` |
| [0008](docs/decisions/0008-backups-restic-r2.md) | Backups with restic to Cloudflare R2 | Nightly CronJob per app, consistent SQLite copy, encrypted snapshots off-site, healthchecks.io ping; restore tested |
| [0009](docs/decisions/0009-ci-github-actions.md) | Repository checks with GitHub Actions | yamllint, kustomize build and kubeconform on every Flux path, secrets encrypted; `main` only through pull requests with a green check |
| [0010](docs/decisions/0010-node-memory-reservations.md) | Reserve node memory and evict before the node starves | Reserved memory for k3s and the system, a memory eviction threshold, `GOMEMLIMIT` for k3s |
| [0011](docs/decisions/0011-renovate-fine-grained-token.md) | A fine-grained GitHub token for Renovate | Token limited to four repositories and the permissions Renovate uses, expires yearly; classic token revoked |
| [0012](docs/decisions/0012-unattended-upgrades.md) | Automatic Debian updates on the node, reboots stay manual | `unattended-upgrades` with Debian's default origins and Tailscale at 04:30, no automatic reboot; Raspberry Pi packages and the reboot in the monthly patch session |
| [0013](docs/decisions/0013-tailscale-resources-infrastructure-configs.md) | Tailscale resources through a default ProxyClass, in a separate configs layer | Operator resources in plain HelmRelease values, proxy resources in a default ProxyClass; new `infrastructure-configs` Kustomization after the controllers |
| [0014](docs/decisions/0014-weekly-restore-check.md) | A weekly restore check for the backups | Every Sunday the newest snapshot is restored into a scratch volume and checked: age, integrity, data present, key file; own healthchecks.io check |
| [0015](docs/decisions/0015-renovate-on-github-actions.md) | Run Renovate on GitHub Actions instead of in the cluster | Scheduled workflow with the same version, settings and token; the CronJob, its namespace and Secret removed |
| [0016](docs/decisions/0016-no-flux-image-automation.md) | No Flux image automation (rejected) | Image updates stay as Renovate pull requests through the CI gate; no write key for Flux, no extra controllers |
| [0017](docs/decisions/0017-node-config-in-git.md) | The node's own configuration in Git | k3s config and drop-ins under `node/`, installed and checked for drift with a runbook; console autologin removed |

## Postmortems

| Date | Incident |
|---|---|
| [2026-10-22](docs/postmortems/2026-10-22-renovate-images.md) | Node disk filled by unpinned Renovate images |
| [2026-10-22](docs/postmortems/2026-10-22-grafana-stuck-rollout.md) | Grafana rollout stuck for 71 days on a missing Secret key |
| [2026-10-28](docs/postmortems/2026-10-28-security-advisories.md) | Two security advisories in one week: eMudhra CA keys and Tailworm |
| [2026-11-04](docs/postmortems/2026-11-04-github-outage.md) | Flux could not fetch from GitHub during a GitHub outage |
| [2026-11-11](docs/postmortems/2026-11-11-coredns-memory-pressure.md) | CoreDNS restarted and the node went NotReady under memory pressure |

## Runbooks

| Runbook | When to use it |
|---|---|
| [Patch the node](docs/runbooks/patch-the-node.md) | Install OS updates and reboot the node; tested on 2026-11-17 (379 packages, new kernel) |
| [Set up the node](docs/runbooks/set-up-the-node.md) | Bring a fresh Raspberry Pi OS install to the node's settings, or check the running node against Git; drift check tested on 2026-12-13 |
| [Restore a PVC](docs/runbooks/restore-a-pvc.md) | A PVC is deleted or its data is broken; tested with Vaultwarden on 2026-11-10 |

## Security advisories

| Advisory | Published | Affected here | Response | Status |
|---|---|---|---|---|
| eMudhra intermediate CA key compromise | 2026-10-20 | cloudflared (both tunnels); the node's CA store; images with their own CA store (cluster-status, publicendpoint-operator); Flux | cloudflared upgraded to 2026.10.2, then 2026.10.5; node `ca-certificates` updated; cluster-status and publicendpoint-operator rebuilt on a current Python base image; Flux upgraded to 2.10.0 (Go 1.27.3) | Mitigated |
| Tailworm (Tailscale SSH and serve flaws; bulletins TS-2026-014 to TS-2026-017) | 2026-10-25 | Tailscale on the node and the operator proxies | Verified that Tailscale SSH is off on every node and proxy and that no serve forward points at a Unix socket; removed the default Tailscale SSH policy rule. Node on 1.104.4 since 2026-10-28; operator and proxies upgraded to 1.104.4 on 2026-11-11 | Fixed |

## License

MIT, see [LICENSE](LICENSE).
