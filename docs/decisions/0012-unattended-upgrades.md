# 0012: Automatic Debian updates on the node, reboots stay manual

## Status

Accepted (2026-11-17). Tailscale added on 2026-11-29. Revisit when the second node arrives.

## Context

On 2026-11-17 the node had been up for 145 days and was 379 packages behind, including openssl. Patching depended on me remembering to do it. The patch session itself went well ([runbook](../runbooks/patch-the-node.md)), but between sessions security fixes waited for months.

The node is a single Raspberry Pi. A reboot takes the whole cluster down for a few minutes, so I don't want reboots to happen while nobody is watching.

Raspberry Pi OS takes packages from two places:

- Debian's own repositories, including `trixie-security`.
- Raspberry Pi's repository (`archive.raspberrypi.com`): the kernel, the firmware, and Raspberry Pi's own builds of some Debian packages. openssl is one of them (`3.5.9-1~deb13u1+rpt1`, only available from that repository). This repository doesn't label anything as a security update.

k3s is not an apt package (it was installed with its install script), so apt never changes Kubernetes itself.

## Decision

Install `unattended-upgrades` and let it install Debian updates every day, without rebooting. Everything else stays in the manual patch session, which also does the reboot.

- **What it installs:** Debian's default origins, which I kept: Debian stable updates (point releases, reviewed by the Debian release team) and `trixie-security`. Since 2026-11-29 also Tailscale from `pkgs.tailscale.com` (`origin=Tailscale,codename=${distro_codename},label=Tailscale`, in the same local file): fixes for the node's own tailnet connection shouldn't wait a month, as they did during the October advisories. Not the Raspberry Pi repository.
- **No automatic reboot:** `Unattended-Upgrade::Automatic-Reboot "false"` in `/etc/apt/apt.conf.d/52unattended-upgrades-local`. That is the default already; the file makes the decision visible on the node. It is a separate file because the package's own `50unattended-upgrades` is a conffile: editing it would make every package upgrade ask which version to keep.
- **When:** a systemd timer drop-in, `/etc/systemd/system/apt-daily-upgrade.timer.d/schedule.conf`, moves the daily run to 04:30 (plus up to 15 minutes random delay), between the 03:30 backup and Renovate's 07:00 run. The default was 06:00 plus up to an hour, which could overlap with Renovate, the node's biggest memory spike. The drop-in starts with an empty `OnCalendar=`, because `OnCalendar` is a list and a drop-in would otherwise add to it. Since 2026-12-06 Renovate runs on GitHub Actions ([0015](0015-renovate-on-github-actions.md)); 04:30 stays, between the backup and the Sunday restore check ([0014](0014-weekly-restore-check.md)).
- **Manual patch session**, about monthly, with the runbook: Raspberry Pi packages (kernel, firmware, openssl), the reboot, and removing unused images.

## Consequences

- Debian fixes land within a day instead of waiting for the next session.
- A library update only takes effect when the processes using it restart. Until the next reboot some processes keep running the old version.
- Security fixes from the Raspberry Pi repository, openssl among them, still wait for the manual session. Missing a month means missing those fixes.
- Something can change on the node without me watching. If a Debian update breaks something, the cause is in `/var/log/unattended-upgrades/` and `/var/log/apt/history.log`.
- A Tailscale update restarts `tailscaled`, which drops an SSH session over the tailnet for a few seconds. I often work on the node around that time, so node work runs in `tmux`, which keeps going through the drop. The four proxies in the cluster are separate (the operator and its chart manage them) and don't restart.
- Tailscale updates arrive up to about a day after release. `apt-daily.timer` refreshes the package lists at a random time, and the install only runs at 04:30, so a release that reaches the lists after 04:30 waits for the next night. Proven twice: 1.104.7 to 1.106.3 on 2026-12-04, and 1.106.4 on 2026-12-06, a day after it was published.
- Changing the timer's schedule made it run once right after `daemon-reload` (the timer is `Persistent=true`, and with the new schedule a run counted as missed). It found nothing to install.
- The node configuration is still not in Git (see [0010](0010-node-memory-reservations.md)). These two files join the list for the rebuild drill.
- Alternatives considered:
  - **Manual patching only.** Every change is watched, but it depends on remembering, which is how the node reached 145 days.
  - **Automatic reboots too.** Fully hands-off, but on a single node that is unwatched downtime. With two nodes, one can be drained and rebooted while the other runs the pods; that is when to revisit this.
  - **Tailscale's own auto-update** (`tailscale set --auto-update`). It uses apt too, but runs at a time Tailscale picks, which would be a second, unscheduled update mechanism next to this one.
  - **Adding the Raspberry Pi repository to the allowed origins.** It would cover openssl, but also the kernel and firmware, which need a reboot and are the riskiest updates on a Pi. They stay in the watched session.
