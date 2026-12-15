# 0001: Forgejo setup

## Status

Accepted (2026-10-19)

## Context

I wanted a self-hosted Git server on the cluster. The cluster is a single Raspberry Pi with 4 GB of RAM, and the public face of this project is the GitHub repository, not this server.

## Decision

- Forgejo 15 LTS, not the newest release. Forgejo cannot be downgraded: once a newer version has migrated the database, the only way back is restoring a backup. LTS releases get fixes for about 15 months (15 until July 2027), regular releases for about 3. Renovate only proposes updates within the 15 line.
- Tailscale only, no public tunnel, the same way as Vaultwarden. A public login page attracts brute-force attempts and spam sign-ups, and has to be patched at once on every security release. Git over HTTPS works from any tailnet device. SSH is disabled.
- The rootless image, which runs as UID 1000. Only the `fix-permissions` initContainer runs as root, to create and chown the data directory, because `fsGroup` has no effect on k3s `local-path` volumes.
- SQLite. No separate database pod, which saves memory. With one replica on one node, a client-server database would add cost without adding availability.
- One PVC, mounted with `subPath: data` at `/var/lib/gitea`. The image keeps repositories, the database and `app.ini` under that path. `app.ini` holds generated secrets such as `SECRET_KEY`, so it has to be on the PVC. Deleting the pod showed that it survives.

## Consequences

- Forgejo is not reachable from the internet.
- One planned major upgrade per year, done by hand, after a dump.
- SQLite rules out more than one replica.
- On the node, UID 1000 is the login user, who can read Forgejo's data without sudo. Acceptable on a single-user node.
- Forgejo holds one repository: a mirror of `pi-cluster`, pulled from GitHub (since 2026-12-15). CI runs on GitHub Actions ([0009](0009-ci-github-actions.md)), because a runner needs memory the node doesn't have. I keep Forgejo as a stateful app to practise upgrades on.

## Alternatives considered

- The newest release (17 at the time). It had been out for four days, and its new features are not needed for a personal Git server.
- Public through a Cloudflare tunnel. Not needed: the public repository is on GitHub.
- A second mount at `/etc/gitea` for the config, as in older examples. This image never writes there.
