#!/usr/bin/env bash
# Checks everything Flux applies before Flux sees it. CI runs this on every push; I run it before pushing.
# Needs: yamllint, kustomize, kubeconform, yq.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

# Schemas for custom resources (HelmRelease, ServiceMonitor, ProxyClass, ...).
SCHEMAS='https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json'

# Skipped: Secret (sops adds fields the schema doesn't know),
# CustomResourceDefinition (kubeconform has no schema for it; the API server validates it) and
# PublicEndpoint (my own CRD, not in any catalog).
validate() {
  kubeconform -strict -summary -kubernetes-version 1.35.5 \
    -schema-location default -schema-location "$SCHEMAS" \
    -skip Secret,CustomResourceDefinition,PublicEndpoint "$@"
}

echo "== yamllint"
yamllint --strict apps/ clusters/ infrastructure/ monitoring/

echo "== kustomize build + kubeconform"
# Every path a Flux Kustomization points to, read from clusters/staging, plus Flux itself.
# Read into a variable first: inside "for ... in $(...)" a failing yq would go unnoticed.
paths=$(yq -N 'select(.kind == "Kustomization") | .spec.path' clusters/staging/*.yaml)
# Counted with grep, so a yq that prints too little can't pass.
expected=$(grep -h '^kind: Kustomization$' clusters/staging/*.yaml | wc -l)
if [ "$(echo "$paths" | grep -c .)" -ne "$expected" ]; then
  echo "found $expected Flux Kustomizations but read these paths:"
  echo "$paths"
  exit 1
fi
for path in $paths ./clusters/staging/flux-system; do
  echo "-- $path"
  out=$(kustomize build "$path")
  echo "$out" | validate
  # kubeconform skips Secrets, and the checks below only see files named *.sops.yaml.
  plain=$(echo "$out" | yq 'select(.kind == "Secret" and .sops == null) | .metadata.namespace + "/" + .metadata.name')
  if [ -n "$plain" ]; then
    echo "Secret without sops encryption: $plain"
    exit 1
  fi
done
# The Flux Kustomization objects themselves are in no build.
echo "-- ./clusters/staging"
validate clusters/staging/*.yaml

echo "== secrets encrypted"
# Whole repo, not only apps/: secrets also live in infrastructure/ and monitoring/.
# .sops.yaml at the repo root is the SOPS config, not a secret.
for f in $(git ls-files '*.sops.yaml' | grep -v '^\.sops\.yaml$'); do
  grep -q '^sops:' "$f" || {
    echo "not encrypted: $f"
    exit 1
  }
done

echo "== no plaintext values in secrets"
# A sops: block alone isn't enough: a value added by hand after encrypting stays plaintext.
for f in $(git ls-files '*.sops.yaml' | grep -v '^\.sops\.yaml$'); do
  plain=$(yq '[(.data // {}) + (.stringData // {}) | .[] | select(tostring | test("^ENC\\[") | not)] | length' "$f")

  if [ "$plain" -ne 0 ]; then
    echo "plaintext value in: $f"
    exit 1
  fi
done

echo "== all checks passed"
