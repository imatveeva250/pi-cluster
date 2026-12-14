# 0017: The node's own configuration in Git

## Status

Accepted (2026-12-13)

## Context

Everything in the cluster comes from Git, but the node underneath did not. Several decisions live in files on the Pi itself:

- `/etc/rancher/k3s/config.yaml`: Traefik, ServiceLB and the Helm controller off ([0004](0004-disable-traefik-servicelb.md)), the memory reservations and the memory eviction threshold ([0010](0010-node-memory-reservations.md)).
- A systemd drop-in with `GOMEMLIMIT` for k3s ([0010](0010-node-memory-reservations.md)).
- Two apt files and a timer drop-in for the nightly updates ([0012](0012-unattended-upgrades.md)).
- Settings that are commands, not files: boot without a desktop, rpcbind masked.

If the SSD failed, a reinstall would bring k3s back without its memory safety net, and nothing would say so.

An inventory of the node also found something nobody had written down: a console autologin for `getty@tty1`, set up by the OS image. With it, anyone with a keyboard and a screen at the Pi got a shell without a password.

## Decision

- The files are in the repo under `node/`, at their real path under `/`. `node/etc/rancher/k3s/config.yaml` belongs in `/etc/rancher/k3s/config.yaml`, so each file's place needs no explanation. Flux never reads `node/`.
- A runbook installs them: [set up the node](../runbooks/set-up-the-node.md). It copies the files, installs them, and applies the settings that are commands. Every step has a check. On a fresh install the files go in before k3s starts for the first time, because k3s reads `config.yaml` at its first start.
- The same runbook checks for drift, with `cmp` between each file in the repo and its copy on the node.
- The console autologin is removed, and the runbook removes it on a new install.
- Secrets stay out. The admin kubeconfig and the k3s token are created by k3s and never go into Git. The addresses in `config.yaml` are private LAN and tailnet addresses.

## Consequences

- A rebuilt node gets the same settings as the old one, from one place, with a check after each step.
- The drift check is manual. A change made on the node without a pull request stays invisible until someone runs it. I run it after node work.
- The full set-up, from a fresh OS to a running k3s, is not tested yet.

## Alternatives considered

- Ansible. It would apply the files and check drift in one command, and it is what this job looks like at work. For one node and five files it is one more tool to learn and run.
- cloud-init user-data, which Raspberry Pi Imager already uses for the user and SSH key. It only runs on the first boot, so it can't check a running node, and changing a setting would mean reflashing.
- A script instead of a runbook. Faster to run, but harder to follow when a step fails halfway.
