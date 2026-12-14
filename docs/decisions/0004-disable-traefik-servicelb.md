# 0004: Disable Traefik, ServiceLB and the k3s Helm controller

## Status

Accepted (2026-10-23)

## Context

k3s installs Traefik as the default ingress controller, and ServiceLB to give LoadBalancer Services an address on the node. In this cluster no Ingress uses Traefik: private apps use the Tailscale ingress class, public apps use Cloudflare tunnels. Traefik's LoadBalancer Service still bound ports 80 and 443 on the node's LAN address and served nothing, and it used memory on a 4 GB node.

k3s deploys Traefik through its embedded Helm controller. Flux runs its own Helm controller for the HelmReleases in this repository, so the k3s one is not needed for anything else.

## Decision

Disable Traefik, ServiceLB and the k3s Helm controller in `/etc/rancher/k3s/config.yaml`:

    disable:
      - traefik
      - servicelb
    disable-helm-controller: true

All k3s settings live in this file, not in systemd unit flags, so a reinstall with the install script cannot drop them. The file is in Git under `node/` ([0017](0017-node-config-in-git.md)).

## Consequences

- No ingress controller runs on the node, and nothing listens on ports 80 or 443.
- It freed about 86Mi, Traefik's 7-day peak.
- A LoadBalancer Service would get no address. None exist.
- `--disable=helm-controller` had been set as a unit flag and was a no-op: `disable` only accepts packaged components. The real switch is `disable-helm-controller`.
- Removal order matters on a running cluster. With both disabled in one restart, ServiceLB stopped before it could remove its cleanup finalizer from Traefik's Service, and the uninstall hung until the finalizer was removed by hand. On a fresh install the components are never deployed.
