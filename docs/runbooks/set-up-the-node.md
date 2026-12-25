# Set up the node

Use this to bring a fresh Raspberry Pi OS install to the state the cluster expects, or to check
that the running node still matches Git. The node's own settings live in [`node/`](../../node),
each file at its real path under `/`: `node/etc/rancher/k3s/config.yaml` belongs in
`/etc/rancher/k3s/config.yaml`. Flux never reads that folder; these files are installed by hand
with the steps below ([0017](../decisions/0017-node-config-in-git.md)).

| File | What it does |
|---|---|
| `etc/rancher/k3s/config.yaml` | k3s settings: the API certificate's extra addresses, Traefik, ServiceLB and the Helm controller off ([0004](../decisions/0004-disable-traefik-servicelb.md)), memory reservations and eviction ([0010](../decisions/0010-node-memory-reservations.md)), cluster DNS upstream from `k3s-resolv.conf` |
| `etc/k3s-resolv.conf` | Public DNS servers for CoreDNS, so cluster DNS does not depend on Tailscale's resolver ([postmortem](../postmortems/2026-12-24-tailscale-key-expiry.md)) |
| `etc/systemd/system/k3s.service.d/memory.conf` | `GOMEMLIMIT` for k3s ([0010](../decisions/0010-node-memory-reservations.md)) |
| `etc/apt/apt.conf.d/20auto-upgrades` | Turns on the daily apt runs ([0012](../decisions/0012-unattended-upgrades.md)) |
| `etc/apt/apt.conf.d/52unattended-upgrades-local` | No automatic reboot, Tailscale updates included ([0012](../decisions/0012-unattended-upgrades.md)) |
| `etc/systemd/system/apt-daily-upgrade.timer.d/schedule.conf` | The daily install runs at 04:30 ([0012](../decisions/0012-unattended-upgrades.md)) |

Not in Git, on purpose: `/etc/rancher/k3s/k3s.yaml` (the admin kubeconfig) and the k3s token.
Both are secrets, and k3s creates them on the first start.

Tested on 2026-12-13 as a check against the running node (the "Check the node against Git"
section). The full set-up is tested in the rebuild drill.

## Before you start

- Run from the repo root on the laptop. Set the node's address once:
  `PI=venetica@100.87.75.69` (the tailnet address; the LAN address works too).
- For a fresh install: Raspberry Pi OS **Lite** (trixie, 64-bit), no desktop. In Raspberry Pi
  Imager set the user `venetica`, the SSH key, and the hostname.

## Steps

After every step there is a check. Don't go on until the check passes.

### 1. Copy the files to the node (laptop)

```bash
scp -r node "$PI":/tmp/
```

Check: `ssh "$PI" find /tmp/node -type f | wc -l` prints `5`.

### 2. Packages (Pi)

```bash
sudo apt update
sudo apt install -y tmux unattended-upgrades
```

Check: `dpkg -l tmux unattended-upgrades | grep -c '^ii'` prints `2`.

### 3. Install the files (Pi)

```bash
cd /tmp/node
for f in $(find etc -type f); do sudo install -D -m 0644 "$f" "/$f"; done
sudo systemctl daemon-reload
```

`install -D` creates missing folders, and `-m 0644` gives every file the same mode. The files
go in after the packages, so a package's own set-up can't change them.

Check: the section "Check the node against Git" below shows `same` for every file.

### 4. One-off settings (Pi)

```bash
sudo systemctl set-default multi-user.target
sudo systemctl mask --now rpcbind.service rpcbind.socket
sudo rm -rf /etc/systemd/system/getty@tty1.service.d
sudo systemctl daemon-reload
sudo rm /etc/sudoers.d/90-cloud-init-users
```

- `multi-user.target`: boot without a desktop, even if one gets installed.
- rpcbind comes with the NFS client tools and listens on port 111 on every interface. Nothing
  here uses it.
- The `getty@tty1` drop-in is console autologin: whoever plugs in a keyboard and a screen gets
  a shell. Raspberry Pi OS can set it up; the node must not have it.
- `90-cloud-init-users` lets my user run `sudo` without a password, so anyone with my login
  gets root at once. Without it, the `sudo` group rule in `/etc/sudoers` still applies, with a
  password. It goes last, so the commands above don't ask for the password yet. Raspberry Pi
  Imager sets the password; `sudo passwd -S $USER` must show `P` before this step.

Check:

```bash
systemctl get-default
systemctl is-enabled rpcbind.service rpcbind.socket
systemctl cat getty@tty1 | grep -c autologin
sudo -k; sudo grep -rl NOPASSWD /etc/sudoers /etc/sudoers.d/
```

`multi-user.target`, `masked` twice, and `0`. Then `sudo` asks for the password, and the
`grep` prints nothing.

### 5. Install k3s (Pi, fresh install only)

`config.yaml` must be in place before k3s starts for the first time: otherwise it starts with
Traefik and ServiceLB, and without the memory reservations.

```bash
curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION=v1.35.5+k3s1 sh -
```

Use the version the cluster runs (`kubectl get nodes` on the laptop shows it).

Check:

```bash
systemctl show k3s -p Environment
sudo k3s kubectl get --raw /api/v1/nodes/$(hostname | tr A-Z a-z)/proxy/configz | grep -o '"kubeReserved":{[^}]*}'
```

`GOMEMLIMIT=700MiB`, and `"kubeReserved":{"memory":"800Mi"}`.

### 6. Clean up (Pi)

```bash
rm -r /tmp/node
```

## Check the node against Git

Run this after any change on the node, and before the rebuild drill. Steps 1 and 6 around it
copy and remove the files.

```bash
cd /tmp/node
for f in $(find etc -type f); do sudo cmp -s "$f" "/$f" && echo "same      /$f" || echo "DIFFERENT /$f"; done
```

Check: `same` for all six files. For a `DIFFERENT` line, `sudo diff "$f" "/$f"` shows what
changed. Decide which side is right: change the node through these steps, or change the file
in Git through a pull request.
