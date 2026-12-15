#!/usr/bin/env bash
# make demo-patch: publish hello-worf 0.1.1, rebuild the same spec, show the
# new digest and the package change in the SBOM.
set -euo pipefail
cd "$(dirname "$0")/.."
REF=worf/hello-worf:demo

say() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
[ -f .demo-digest ] || { echo "run 'make demo' first" >&2; exit 1; }
old=$(awk '{print $2}' .demo-digest)

say "Patch released: publish hello-worf 0.1.1"
hack/publish.sh demo/packages/x86_64/hello-worf-0.1.1-r0.apk | tail -1

say "Rebuild $REF (same spec, no changes)"
out=$(hack/build.sh demo/hello-worf.apko.yaml $REF)
new=$(echo "$out" | awk '/^digest/ {print $2}')
ver=$(echo "$out" | awk '/^pkg hello-worf / {print $3}')

say "Result"
printf '  before: %s  hello-worf 0.1.0-r0\n' "$old"
printf '  after:  %s  hello-worf %s\n' "$new" "$ver"
[ "$old" != "$new" ] && [ "$ver" = "0.1.1-r0" ] || { echo "patch not picked up" >&2; exit 1; }
echo "digest $new" > .demo-digest
