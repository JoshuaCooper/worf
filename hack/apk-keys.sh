#!/usr/bin/env bash
# Publishes ConfigMap worf-apk-keys (Wolfi key + this cluster's WORF public key)
# into every namespace that verifies WORF packages.
set -euo pipefail
cd "$(dirname "$0")/.."

NAMESPACES=(worf-builds worf-packages)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

kubectl -n worf-packages wait certificate/worf-apk-signing --for=condition=Ready --timeout=120s >/dev/null
kubectl -n worf-packages get secret worf-apk-signing -o jsonpath='{.data.tls\.crt}' \
  | base64 -d | openssl x509 -noout -pubkey > "$tmp/worf-signing.rsa.pub"
cp deploy/base/apk-keys/wolfi-signing.rsa.pub "$tmp/"

for ns in "${NAMESPACES[@]}"; do
  kubectl -n "$ns" create configmap worf-apk-keys \
    --from-file="$tmp/wolfi-signing.rsa.pub" --from-file="$tmp/worf-signing.rsa.pub" \
    --dry-run=client -o yaml \
    | kubectl label --local -f - app.kubernetes.io/part-of=worf -o yaml \
    | kubectl apply -f - >/dev/null
done

echo "worf-apk-keys: WORF key sha256 $(sha256sum "$tmp/worf-signing.rsa.pub" | cut -c1-16)…"
