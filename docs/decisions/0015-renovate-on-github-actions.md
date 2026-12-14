# 0015: Run Renovate on GitHub Actions instead of in the cluster

## Status

Accepted (2026-12-06)

## Context

Renovate ran as a CronJob in the `renovate` namespace, every six hours. It opens pull requests that Flux deploys once they are merged, so it is the tool that changes the cluster. Running it inside that same cluster had three costs:

- **It depended on the cluster it updates.** When the cluster has a problem, Renovate has it too, at the moment when updates matter most.
- **Memory.** One run takes about 600 MiB on a node with 4 GB. That spike was behind the first real alert on 28 October (three manual runs in 25 minutes) and the CoreDNS restart on 11 November ([postmortem](../postmortems/2026-11-11-coredns-memory-pressure.md)). I worked around it with a low memory request, so Renovate is the first pod evicted ([0010](0010-node-memory-reservations.md)), and a rule never to start a run by hand right after rollouts.
- **Things to secure and rebuild.** A namespace, a CronJob without a securityContext, and a Secret holding a token that can write to four repositories. Each of them needs pod security, network rules and a place in the rebuild from scratch.

CI already runs on GitHub Actions ([0009](0009-ci-github-actions.md)), and so do the image builds of my own apps.

## Decision

Renovate runs as a GitHub Actions workflow, `.github/workflows/renovate.yaml`, with the official `renovatebot/github-action`.

- **Nothing changes except where it runs.** Same Renovate version (44.251.0, pinned with `renovate-version`), same settings (the three values from the old ConfigMap are now `env` in the workflow), same four repositories, same fine-grained token ([0011](0011-renovate-fine-grained-token.md)). Version updates come later as normal Renovate pull requests; Renovate tracks its own version in the workflow.
- **The token is a repository Actions secret**, `RENOVATE_TOKEN`. It was piped from the SOPS file straight into `gh secret set`, so it never showed on screen. Not the workflow's built-in `GITHUB_TOKEN`: pull requests opened with it don't start other workflows, so the required `apps` check would never run and `main` would refuse every Renovate pull request.
- **`permissions: {}`.** The built-in token gets no permissions at all; every write goes through the Renovate token, which is limited to four repositories.
- **Schedule `17 */6 * * *` (UTC)**, the same rhythm as before. Not at minute 0, because GitHub delays scheduled runs at the start of the hour when it is busy. `workflow_dispatch` stays for runs by hand, and `concurrency` keeps two runs from overlapping, like `concurrencyPolicy: Forbid` did.
- **The CronJob, its ConfigMap, the Secret and the namespace are removed from Git**, and Flux deletes them (`prune: true`).

The switch was done in two pull requests: first the workflow with only `workflow_dispatch`, tested with a manual run while the CronJob kept its slots (green, 6m45s, all four repositories finished, the Dependency Dashboard updated); then the schedule and the removal together, so there was never a time with no Renovate or two on a schedule.

## Consequences

- Renovate no longer uses memory, CPU or disk on the node, and no Renovate images are left in containerd to prune.
- Renovate keeps working when the cluster doesn't. It depends on GitHub, which Flux and CI depend on already.
- A run that fails no longer raises `KubeJobFailed` in my alerts. GitHub emails me when a scheduled run fails instead.
- GitHub turns off scheduled workflows in a public repository after 60 days without activity. Renovate's own pull requests and my merges keep the repository active; if it ever happens, the Actions tab shows it and one click turns it back on.
- The token renewal ([0011](0011-renovate-fine-grained-token.md)) now updates the Actions secret instead of a SOPS file.
- Tested on 2026-12-06: the scheduled runs started on their own every six hours, all green.
- Renovate opens pull requests with my own token, so GitHub shows me as their author and doesn't notify me about them. On 2026-12-06 I found eight Renovate pull requests that had been open for up to 18 days. I now list the open pull requests of all four repositories once a week.
- Every run starts on a fresh runner without a cache, so it clones all four repositories each time. At about seven minutes every six hours that costs nothing on public repositories.
- Alternatives considered:
  - **Mend's hosted Renovate app.** Nothing to run, but a third-party app gets access to my repositories, and the settings and version are no longer mine in Git.
  - **Keeping it in the cluster with more room** (a higher memory request, or pinning it to one node). It solves the memory, not the dependency on the cluster or the things to secure and rebuild.
  - **A GitHub App instead of the token.** Short-lived tokens and no yearly renewal, but an app registration and a private key to keep. A bot author would also make GitHub notify me about its pull requests. The same reasoning as in [0011](0011-renovate-fine-grained-token.md); it is the next step if the setup grows.
