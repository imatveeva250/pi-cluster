# 0007: Manage the Tailscale operator with Flux

## Status

Accepted (2026-10-28)

## Context

The Tailscale Kubernetes operator gives the private apps their tailnet addresses: each Tailscale Ingress gets a proxy pod with its own device on the tailnet. It was installed in August with `helm install`, outside Git. Everything else in the cluster comes from this repository through Flux.

Being outside Git had three costs:

- A rebuild from Git would bring back every app, but nothing to serve their Tailscale Ingresses.
- Renovate scans the repository, so it could not see the operator, and nothing proposed updates. The operator was several versions behind when the October security advisories called for an upgrade.
- The OAuth client credentials existed only in the cluster.

The chart renders the Secret `operator-oauth` from two values, so Helm owns that Secret.

## Decision

Flux manages the operator through a HelmRepository and a HelmRelease, and adopted the existing release instead of reinstalling it.

- Adoption, not reinstall. Helm keeps release state in the cluster, and Flux's helm-controller reads the same state, so a HelmRelease with the same release name and namespace takes over the existing release with an upgrade. A reinstall would have created new proxy devices with new names and broken URLs that depend on them, such as Forgejo's `ROOT_URL`.
- The adoption changes nothing: same chart version, same values, no other changes in the same commit. Before pushing, I compared the manifests Helm was running (`helm get manifest`) with what the chart renders from the same values (`helm template`).
- The OAuth values come from a SOPS-encrypted Secret through `valuesFrom`, and the chart keeps rendering `operator-oauth` as before. A separately managed Secret of the same name would not work: once the chart stops rendering it, Helm deletes it on the next upgrade.
- The namespace is in Git, with the label it already had.

## Consequences

- No proxy restarted, and no Tailscale address changed. The operator itself restarted once, because the earlier manual upgrade had used `--reuse-values` and missed one new chart default. The comparison before pushing found this.
- Renovate sees the chart and proposes updates as pull requests. This needed its `flux` manager to scan HelmRelease files, which it does not do by default.
- Nothing in the cluster is installed by hand anymore: `helm list -A` and `flux get helmreleases -A` show the same releases.
- Deleting the HelmRelease from Git would uninstall the operator, and deleting the namespace would remove every proxy's device state.
- Device state lives in Secrets that the operator writes, not in Git. A rebuild needs the old devices removed in the Tailscale admin console first, or the new proxies get suffixed names.
- Resources for the operator and its proxies came later: see [0013](0013-tailscale-resources-infrastructure-configs.md).

## Alternatives considered

- Keeping the Helm CLI. The three costs above remain.
- Committing `helm template` output as plain manifests. Chart upgrades become manual re-renders, and Renovate cannot follow them.
