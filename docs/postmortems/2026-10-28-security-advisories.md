# Two security advisories in one week: eMudhra CA keys and Tailworm

- Date: 2026-10-28 (response day; advisories from 2026-10-17 to 2026-10-25)
- Impact: no known exploitation and no downtime. Several components ran affected versions for
  one to two weeks after the advisories, and the Tailscale operator was months behind.

## What happened

- 2026-10-17: a researcher reported that the private keys of eight eMudhra intermediate CAs
  had been recovered. On 2026-10-20 Cloudflare published its report, and root stores
  distrusted the chain. Anything that still trusted it could accept certificates made with
  those keys.
- 2026-10-25: "Tailworm" was published: flaws in Tailscale SSH and Tailscale serve, tested
  on Tailscale 1.104.2. Using them needed a device on the tailnet with SSH allowed by
  policy.
- 2026-10-28: I went through both, component by component.
  - **Am I exposed to Tailworm?** Tailscale SSH was off on the laptop, the node and all four
    proxies (`RunSSH: false`), and every serve config forwards to a ClusterIP, not a Unix
    socket. Not exposed. I deleted Tailscale's default SSH policy rule anyway, since nothing
    uses it.
  - **Where does Tailscale run?** On the node (an apt package, 1.102.2) and in the cluster
    (the operator and its proxies). The node went to 1.104.4, the fix release, the same day.
    The operator was still on 1.98.9: it had been installed by hand with `helm install` in
    August, outside Git. I upgraded it by hand to 1.104.2 and moved it under Flux
    ([0007](../decisions/0007-tailscale-operator-flux.md)).
  - **Where does the eMudhra chain matter?** The node's CA store (`ca-certificates`
    updated), cloudflared in both tunnels (upgraded; Renovate had proposed the new version
    a week earlier, and nobody had looked at the pull request), my own images with their own
    CA store, and Flux.
- 2026-11-03: cluster-status and the PublicEndpoint operator released on a current Python
  base image with the updated `ca-certificates`, and Flux upgraded to 2.10.0, built with a
  newer Go. eMudhra mitigated.
- 2026-11-11: the operator and its proxies upgraded to 1.104.4, this time as a normal Flux
  upgrade. Tailworm fixed everywhere.

The status of both is in the README's "Security advisories" table.

## Why

- **Something outside Git is invisible to update tooling.** Renovate scans this repository.
  The Tailscale operator wasn't in it, so no pull request ever proposed an update, and it
  fell months behind while everything else was current.
- **An update nobody reads isn't an update.** The cloudflared pull request sat open for a
  week. Renovate only says that a new version exists, not that it fixes something serious.
- **Pinned base images freeze their CA store.** My images pin an exact Python base tag, and
  an official image is rebuilt under the same tag only while that tag is current. A new CA
  store needed a new release of each app.
- **Node packages were updated by hand, without a rhythm.** The node waited for me to
  remember, and three weeks later it had been up for 145 days with 379 packages pending.

## What changed

- The Tailscale operator is managed by Flux, and Renovate proposes its upgrades
  ([0007](../decisions/0007-tailscale-operator-flux.md)).
- Renovate's `flux` manager also scans HelmReleases, and its Dependency Dashboard issue
  lists every open update in one place. Pull requests merge only with a green check
  ([0009](../decisions/0009-ci-github-actions.md)).
- Debian security updates, and since 2026-11-29 Tailscale, install themselves every night;
  the rest goes through a monthly patch session
  ([0012](../decisions/0012-unattended-upgrades.md),
  [runbook](../runbooks/patch-the-node.md)).
- New advisories go into the README table, with what is affected here and what I did.

## Lessons

- The first question for an advisory is "am I exposed?", the second is "where does this
  component run?". Tailscale ran in three places (laptop, node, operator and proxies), and
  each one updates differently.
- Turning off what I don't use pays off on the day of an advisory: with Tailscale SSH off
  everywhere, Tailworm was an upgrade, not an emergency.
- For my own images, releasing is part of patching. A fix in the base image reaches the
  cluster only through a new tag.
- If it isn't in Git, nothing will tell me it is out of date.
