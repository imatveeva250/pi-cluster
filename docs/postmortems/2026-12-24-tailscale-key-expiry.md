# Cluster DNS failed for 25 hours after the node's Tailscale key expired

- Date: 2026-12-24 to 2026-12-25
- Impact: for about 25.5 hours, the cluster could not resolve any name outside it. No alert
  reached Telegram. The Vaultwarden backup on 25 December failed; a manual run replaced it
  about two hours later, so no backup data was lost. Flux could not fetch from GitHub, so
  nothing merged in that time reached the cluster (three Renovate PRs, which only change
  the GitHub Actions workflow). The node could not be reached over Tailscale. My
  PublicEndpoint operator reported both public endpoints down the whole time; its checks
  need DNS too, so this does not show whether they really were down.

## What happened

All times are Amsterdam time (UTC+1).

- 24 Dec 03:30: the Vaultwarden backup ran and succeeded.
- 24 Dec 04:10: tailscaled on the node logged `netmap expiry timer triggered` and zeroed
  its private key. The node's Tailscale key had expired and the node left the tailnet.
- From then on, every lookup of an outside name from a pod failed. Alertmanager logged
  `lookup hc-ping.com on 10.43.0.10:53: server misbehaving`, and the same for
  `api.telegram.org`.
- 24 Dec 04:17: `PublicEndpointDown` fired for both endpoints. 04:27:
  `FluxResourceNotReady` for the GitRepository `flux-system`. Neither could be sent.
- About 04:20: healthchecks.io marked the Watchdog check down, because Alertmanager could no
  longer ping it, and sent me a Telegram message through its own bot. I saw it, but I did not
  have time to check, so I left it.
- 25 Dec 01:00 to 04:21: `FluxResourceNotReady` for the Kustomizations `apps`,
  `infrastructure-configs` and `monitoring-configs`. Not sent.
- 25 Dec 03:30: the Vaultwarden backup Job failed. `KubeJobFailed` fired at 04:17 and could
  not be sent. About 04:30, healthchecks.io marked the backup check down after its one hour
  grace.
- About 05:30: I looked at healthchecks.io and saw both checks red. `kubectl` from the laptop timed
  out (the laptop was also logged out of Tailscale). `tailscale ping veneticapi` answered
  `peer's node key has expired`.
- 05:39: I disabled key expiry for `veneticapi` in the Tailscale admin console. The node
  went from `NeedsLogin` to `Running`, DNS worked again, and the queued alerts reached
  Telegram.
- 05:41: a manual backup (`kubectl -n vaultwarden create job --from=cronjob/vaultwarden-backup`)
  finished.
- After that: the k3s DNS change below, then a CoreDNS restart. `hc-ping.com` resolved
  through 1.1.1.1. All Kustomizations Ready at the current `main`, both endpoints reachable.

## Why

- Tailscale node keys expire after 180 days unless key expiry is disabled. The node had
  been in the tailnet for about 180 days, and I had never disabled it.
- With MagicDNS on, Tailscale writes the node's `/etc/resolv.conf`. It listed only
  `100.100.100.100`, the resolver inside tailscaled.
- k3s gives CoreDNS the node's `/etc/resolv.conf`, and CoreDNS forwards every outside name
  there (`forward . /etc/resolv.conf`).
- With the key expired, tailscaled answered those lookups with an error. So the cluster's
  DNS depended on Tailscale being logged in, which I did not know.
- Both Alertmanager receivers, Telegram and healthchecks.io, need outside DNS. The failure
  that made the alerts fire also stopped them from being sent. healthchecks.io still caught
  it, because it alerts when the pings stop, from outside the cluster.

## What changed

- Key expiry disabled for `veneticapi`. The other devices in the tailnet already have no
  expiry.
- k3s now reads its own resolver file, so cluster DNS no longer goes through Tailscale:
  `resolv-conf: /etc/k3s-resolv.conf` in `node/etc/rancher/k3s/config.yaml`, with 1.1.1.1
  and 9.9.9.9 in `node/etc/k3s-resolv.conf`. k3s restarted, then CoreDNS. I set this in
  the k3s config and not in the CoreDNS ConfigMap, because k3s puts its ConfigMap back on
  restart.

I decided not to change the node's own DNS (`tailscale set --accept-dns=false`). Only apt
and image pulls use it, and with no expiring key left, the remaining risk is a short
tailscaled failure. A failed apt run is retried the next night.

## Lessons

- A dead man's switch outside the cluster is the alert that still works when the cluster
  cannot send. Without healthchecks.io, this would have stayed silent.
- A Watchdog alert is not one alert among others. It means no other alert can reach me, so
  it needs a check the same day, even a quick `tailscale ping` and `kubectl get nodes`.
- A server should not have a credential that expires on a timer nobody watches.
- Where cluster DNS sends outside lookups is decided by the node's `/etc/resolv.conf`, and
  any tool on the node can rewrite that file.
