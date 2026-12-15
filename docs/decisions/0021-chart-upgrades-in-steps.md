# 0021: Upgrade kube-prometheus-stack in steps, with a render diff first

## Status

Accepted (2026-12-15)

## Context

kube-prometheus-stack was thirty majors behind the newest version. One chart update changes the Prometheus operator and its CRDs, Prometheus, Alertmanager, Grafana, kube-state-metrics, node-exporter, RBAC and the alert rules at once. A broken upgrade leaves me without alerts, which is the thing that tells me when something else is broken.

Renovate offered the newest major in one pull request. Its diff is one line, the version, so it shows nothing of what actually changes.

## Decision

I upgrade in steps, one milestone per pull request, each one verified before the next. Every step:

- Render the old and the new chart with my exact values (the `values` of the HelmRelease plus the kube-state-metrics values file) and diff them object by object. I read every Deployment, RBAC and custom resource change.
- Read the upgrade notes for every major skipped, and the notes of the Grafana chart when it changes.
- Pre-pull the new images on the node with `crictl pull`, so the rollout doesn't wait on a slow registry ([0012](0012-unattended-upgrades.md) has the maintenance windows to avoid).
- Merge in a watched session and judge the result only after about ten minutes: Helm revision, pods, scrape targets, firing alerts, Grafana dashboards, memory.

Flux upgrades the CRDs itself (`upgrade.crds: CreateReplace`), so the manual `kubectl apply` of CRDs in the upgrade notes is not needed. Chart major updates are never auto-merged ([0018](0018-renovate-automerge.md)).

## Consequences

- Each step had a diff I could read in one sitting. A single jump would have mixed thirty majors of changes into one review.
- The render diff does not show what an app does at runtime. Grafana 13 moved to a read-only root file system, then failed to update its bundled plugins and left them unloaded, so the dashboards had no data source. One setting fixed it: `preinstall_disabled = true`. Grafana 13 also needs more memory than 12, so its limit went up.
- Prometheus, Alertmanager and node-exporter are distroless now. There is no shell or `wget` inside, so I query Prometheus through the API server's service proxy instead of `kubectl exec`.
- The chart creates a long-lived service account token Secret for scraping the kubelet and the API server.
- Four pull requests and four watched sessions instead of one.

## Alternatives considered

- Merge Renovate's pull request in one jump. Faster, but a failure would be hard to trace to one of many changes, and the rollback would be just as big.
- Replace the chart with separate Prometheus, Grafana and operator installs. More control, but more releases to keep in step, and the chart's alert rules and dashboards would be mine to maintain.
