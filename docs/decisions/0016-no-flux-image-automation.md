# 0016: No Flux image automation

## Status

Rejected (2026-12-06)

## Context

Flux can update image tags by itself. One controller scans registries and picks a version by a rule, and a second one writes the new tag into Git and pushes the commit. It was on my roadmap as a way to learn the rest of Flux.

By the time I got to it, image updates were already handled. Renovate opens a pull request for every new image and chart version ([0015](0015-renovate-on-github-actions.md)), and `main` only accepts pull requests with a green check ([0009](0009-ci-github-actions.md)).

## Decision

I don't use Flux image automation. Image updates stay with Renovate's pull requests.

- It would bypass the gate. Image automation commits straight to a branch. Pushing to `main` would need a bypass in the `protect-main` ruleset, and then updates would deploy without CI and without me reading the release notes. Several updates in this repository needed that reading first: a chart that changed RBAC, an app that can't be downgraded once it has migrated its database.
- Flux would need write access. Today Flux's deploy key is read-only. Image automation needs a key that can push to the repository, stored in the cluster.
- Two more controllers on the node. Both run all the time and keep scanning registries, for a job that Renovate does from GitHub Actions without using the node at all.
- Two tools for one job. Renovate would still be needed for charts, GitHub Actions and the base images of my own apps.

## Consequences

- Updates to running images arrive as pull requests. Patches merge by themselves once the check is green, except for the apps with data; everything else I merge ([0018](0018-renovate-automerge.md)). Nothing changes in the cluster without a merge.
- My own images keep their release flow: a local test, a version tag, then a pull request that bumps the tag.

## Alternatives considered

- Image automation pushing to a separate branch, with a GitHub workflow opening the pull request. It keeps the gate, but it rebuilds what Renovate already does, with more parts.
- Image automation only for my own images, where I control the tags. Still a write key and two controllers, to save one small pull request per release.
