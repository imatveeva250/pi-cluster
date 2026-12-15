# 0019: Pod Security Standards on every app namespace

## Status

Accepted (2026-12-15)

## Context

Nothing stopped a pod from running as root, with extra capabilities or with host access. Most of my pods already ran as non-root users with all capabilities dropped, but nothing enforced it, so one copied manifest could undo it.

Kubernetes has a built-in check for this, Pod Security Admission. A namespace label sets one of three levels: `privileged` (no rules), `baseline` (no host access, no privileged containers, no added capabilities) or `restricted` (also non-root, no privilege escalation, all capabilities dropped and a seccomp profile). The API server then refuses to create a pod that breaks the level.

Before labelling anything I checked every namespace with a server dry run (`kubectl label --dry-run=server ... pod-security.kubernetes.io/enforce=<level>`), which lists the running pods that would break the level and changes nothing. The main finding: no pod had a seccomp profile. Kubernetes doesn't set one by default, so the containers ran with no syscall filter at all. Setting `seccompProfile: RuntimeDefault` gives them the container runtime's default filter, which blocks calls a normal app never makes, like `mount` or `reboot`.

## Decision

First fix the pods, then label the namespaces, so the labels never break a running app.

- Every app pod gets `seccompProfile: RuntimeDefault`.
- `restricted` for `cluster-status`, `publicendpoint-operator` and `vaultwarden`. The backup and restore-check CronJobs and the restore pod from the runbook also meet it.
- `baseline` for `forgejo` and `audiobookshelf`. Their init containers run as root to `chown` the data folders, because `fsGroup` has no effect on local-path volumes. The app containers themselves meet `restricted`.
- `baseline` for `tailscale`. Its proxy pods come from the operator, and they pass `baseline`.
- No label on `monitoring`. node-exporter needs the host's network and process namespaces and host paths, so it fails even `baseline`.
- `flux-system` keeps the `warn: restricted` label from Flux's own manifests, and `kube-system` belongs to k3s.

Only the `enforce` label, without a version label, so each level means its current definition.

## Consequences

- A pod that breaks its namespace's level is never created. The Deployment's ReplicaSet shows a `FailedCreate` event, and there is no pod to look at, so `kubectl describe rs` or `kubectl get events` is where to look.
- With no version label, a Kubernetes upgrade can make `restricted` stricter. Before upgrading k3s I run the dry run again.
- `monitoring` has no guard, so a new pod there gets no check.
- Who may reach a pod is a separate decision: [0020](0020-network-policies.md).

## Alternatives considered

- A `warn` label first, enforce later. The warnings only reach Flux's logs, and the dry run already showed every problem before the change.
- Pinning each level to a Kubernetes version. It needs updating on every upgrade, for a risk the dry run already covers.
- Getting `forgejo` and `audiobookshelf` to `restricted` by changing how their volumes get their owner. More change than the root `chown` in a short init container is worth.
- Moving node-exporter to its own namespace so `monitoring` could be labelled. It changes the chart setup for one pod that needs host access anyway.
