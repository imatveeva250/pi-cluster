# 0009: Repository checks with GitHub Actions

## Status

Accepted (2026-11-11), updated 2026-11-12 (secrets check, protected `main`), 2026-11-23 (plaintext values check), 2026-12-08 (every Flux path)

## Context

Flux applies whatever is on `main`. Until now, the first thing to read a change was Flux itself, on the live cluster. A mistake in a manifest showed up as a Kustomization that was not Ready, and because Flux applies a Kustomization all or nothing, one broken file blocked every other change in the same path.

My most common mistakes are YAML ones: a missing dash that turns a list into a map, a wrong indentation, a typo in a file name in `kustomization.yaml`.

The node has 4 GB of RAM, and memory is what runs out first. One Renovate run (about 600Mi) was already enough to set off a memory alert.

## Decision

A GitHub Actions workflow, `.github/workflows/check.yaml`, runs `scripts/check.sh` on every pull request, on every push to `main`, and by hand. I run the same script on my laptop before pushing.

Changes reach `main` only through a pull request whose check is green. The `protect-main` ruleset requires a pull request (with no approvals, since I can't approve my own) and the status check `apps`, and still blocks force pushes and deletions. The bypass list is empty. In GitOps, merging is deploying: whatever lands on `main`, Flux applies.

It started with the apps (`apps/staging`), where I change things most often. Since 2026-12-08 it covers every path Flux applies:

- **yamllint** on `apps/`, `clusters/`, `infrastructure/` and `monitoring/` with a repository config (`.yamllint.yaml`): line length and document start markers are off, sequences may be indented or not, and SOPS files keep SOPS's own indentation.
- **kustomize build** of every path a Flux Kustomization in `clusters/staging` points to, read from those files with yq, so a new Kustomization is checked without changing the script. Plus `clusters/staging/flux-system`, where Flux itself lives. The build fails on a missing or misspelled file in a `kustomization.yaml`.
- **kubeconform** in strict mode on each rendered path and on the Flux Kustomization files themselves, against the Kubernetes 1.35.5 schemas (the cluster's version). Custom resources (HelmRelease, HelmRepository, ServiceMonitor, ProxyClass, PrometheusRule, the Flux objects) are checked against the schemas in the [datreeio CRDs-catalog](https://github.com/datreeio/CRDs-catalog). Skipped: Secrets, because SOPS adds fields the schema doesn't know; `CustomResourceDefinition`, because kubeconform has no schema for it (the API server validates it); and `PublicEndpoint`, because it is my own CRD and in no catalog.
- **Secrets encrypted**, for the whole repository, not only `apps/`: every tracked `*.sops.yaml` file (except the SOPS config `.sops.yaml`) must contain the `sops:` block that SOPS adds when it encrypts a file.
- **No plaintext values in secrets**: in those same files, every value under `data` and `stringData` must start with `ENC[`, the form SOPS writes. This catches a value added by hand to a file that was encrypted before: the `sops:` block stays, so the first check alone can't see it. The check uses yq, which CI installs at a pinned version like the other tools.

Tool versions are pinned in the workflow; each run installs them on a fresh runner.

## Consequences

- I tested it on a copy of the repository. A missing dash and a misspelled file name in a `kustomization.yaml` turn it red.
- A secret file that was never encrypted turns it red too (tested with an unencrypted copy of a manifest named `*.sops.yaml`).
- A plaintext value in a file that has a `sops:` block turns it red as well (tested with a fake `*.sops.yaml` holding one plain value).
- Every Flux path passed on the first run (2026-12-08). A misspelled field in the Tailscale HelmRelease (`versoin:`) turns it red with `additional properties 'versoin' not allowed`; so does a PrometheusRule with `exp:` instead of `expr:`.
- Not caught yet: a YAML file that exists but is not listed in its `kustomization.yaml`, and an app removed from `apps/staging/kustomization.yaml`. The gate is only as good as what it checks.
- kubeconform checks structure, not meaning. A wrong port or a value copied from another app still passes, as long as it has the right type. A HelmRelease's `values` are free-form in its schema, so a wrong or renamed chart value passes too; chart changes still need a rendered diff before merging.
- The catalog is read from its `main` branch at every run. A change there could turn the check red without any change here, and CI now depends on that repository being reachable. Pinning a commit would avoid both, but someone would have to move the pin; if `main` ever breaks the check, I pin it.
- Nothing runs in the cluster, so CI costs no memory on the node. CI depends on GitHub, which Flux already depends on.
- A red check now blocks the merge, so a broken change can't reach Flux. Every change, mine and Renovate's, goes through a pull request; `gh pr merge --squash --auto` merges it as soon as the check is green.
- If GitHub Actions itself is down, nothing can be merged. The way out is to switch the rule off in the ruleset settings for that time, on purpose and visibly.
- When k3s is upgraded, the Kubernetes version in `scripts/check.sh` changes in the same commit.
- Alternatives considered:
  - Forgejo Actions with a runner in the cluster would keep CI on my own hardware, but the runner and a container per job need memory the node does not have, and Forgejo holds no repositories.
  - A fixed list of paths in the script is easier to read, but goes out of date when a Kustomization is added.
  - Checking only with `flux diff` before each push depends on me remembering to do it, and needs access to the cluster.
