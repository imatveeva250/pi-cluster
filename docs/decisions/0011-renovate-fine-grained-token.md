# 0011: A fine-grained GitHub token for Renovate

## Status

Accepted (2026-11-17)

## Context

Renovate needs a GitHub token to read the repositories and to open branches and pull requests. It used a classic personal access token. A classic token works with broad scopes: this one could write to every repository I own, and it never expired. A leak would have given write access to all of them, with no end date.

Renovate only works on four repositories: `pi-cluster`, `pvc-backup`, `cluster-status` and `publicendpoint-operator`.

## Decision

Replace the classic token with a fine-grained token, limited in three ways:

- Repositories: only the four above.
- Permissions: only the ones Renovate's documentation lists for a fine-grained token. Contents, Pull requests, Issues, Commit statuses and Workflows are read and write; Dependabot alerts and Metadata are read-only.
- Expiry: one year.

The classic token was revoked only after a Renovate run with the new one had gone through all four repositories without errors.

The token is stored as an Actions secret of this repository ([0015](0015-renovate-on-github-actions.md)).

## Consequences

- A leaked token gives access to four repositories, with only the permissions Renovate uses, for at most a year.
- The token has to be renewed every year. A calendar reminder is set for a week before it expires. If I miss it, Renovate stops opening pull requests; nothing in the cluster breaks.
- A new repository for Renovate has to be added to the token too. Otherwise Renovate can't see it.
- Fine-grained tokens can't use GitHub's Checks API, so Renovate can't read the check results itself. The updates it merges by itself go through GitHub's auto-merge, which waits for the required check ([0018](0018-renovate-automerge.md)).

## Alternatives considered

- A GitHub App, which Renovate recommends. Its tokens are short-lived and created on demand, but it needs an app registration, a private key to keep and a step that creates the tokens. For one person and four repositories that is more moving parts than the risk justifies. It is the next step if the setup grows.
- A classic token with fewer scopes. Classic scopes can't be limited to selected repositories, so a leak would still reach all of them.
