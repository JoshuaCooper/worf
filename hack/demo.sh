#!/usr/bin/env bash
# make demo: publish hello-worf 0.1.0 to apk-worf, build an image that pins
# hello-worf@worf, show what landed in the registry.
set -euo pipefail
cd "$(dirname "$0")/.."
REF=worf/hello-worf:demo

say() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }

say "Publish hello-worf 0.1.0 (re-signed with this cluster's WORF key)"
hack/publish.sh demo/packages/x86_64/hello-worf-0.1.0-r0.apk | tail -1

say "Build $REF (Wolfi + hello-worf@worf, through the in-cluster apk frontend)"
out=$(hack/build.sh demo/hello-worf.apko.yaml $REF)
echo "$out" | grep -E '^pkg hello-worf ' | sed 's/^pkg /package: /'
echo "$out" | grep '^digest' | tee .demo-digest
