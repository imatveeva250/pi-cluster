# 0018: Renovate merges small updates by itself

## Status

Accepted (2026-12-14)

## Context

Every Renovate pull request waited for me. I read the diff and the release notes, merged it, and checked the pods or the next run afterwards. For a patch of a CI tool or of an image that keeps no data, that was a lot of work for a small risk. Renovate opens its pull requests with my own token, so GitHub never notifies me about them, and they also waited until my weekly check.

The gate that stops a broken change is already there: `main` only accepts a pull request when the `apps` check is green ([0009](0009-ci-github-actions.md)).

## Decision

Renovate merges these updates by itself:

- Patch updates of container images, GitHub Actions and the CI tools.
- Minor updates of GitHub Actions and the CI tools. They only run in CI, and a broken one turns the check red, so it can't merge.

Everything else stays a pull request that I review and merge:

- The three apps that keep data: audiobookshelf, Forgejo and Vaultwarden, including their init containers. Forgejo can't be downgraded once it has migrated its database.
- Helm charts and Flux. One update there can change RBAC, CRDs or several controllers at once.
- Every major update.

Renovate does not merge anything itself. When it opens a pull request, it turns on GitHub's auto-merge, and GitHub squash-merges once the required check is green. This works with the fine-grained token ([0011](0011-renovate-fine-grained-token.md)), which can't read check results: GitHub reads them, not Renovate.

This is only for this repository. My image repositories have no required check, so auto-merge there would merge without any gate.

## Consequences

- Image patches reach the cluster without me reading them first, also at night. If one breaks something, the alerts in Telegram tell me: `PublicEndpointDown` and `ContainerRestarted` for the apps, `KubeJobFailed` for the backup jobs.
- Renovate's own updates merge by themselves too. A broken one stops the scheduled runs, and no new pull requests come until I fix it by hand.
- Auto-merge is turned on only when a pull request is opened. Pull requests that were already open when the rules changed have to be merged by hand.
- My weekly review is now for charts, Flux, the apps with data and major updates.
- Every change still goes through a pull request and the check. Nothing is pushed to `main` directly ([0016](0016-no-flux-image-automation.md)).

## Alternatives considered

- Keep reviewing every update by hand. Safe, but most of the time went into updates where the check already tells me what I need to know.
- Auto-merge everything that passes the check, including charts and the apps with data. The check only proves that the manifests are valid. It can't see a chart that changes RBAC or a database migration that can't be undone.
