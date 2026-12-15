#!/usr/bin/env bash
# Usage: hack/build.sh path/to/spec.apko.yaml worf/<name>:<tag>
# Builds the spec in worf-builds with apko (packages via the in-cluster apk
# frontend only), pushes to the WORF registry, attaches SBOMs as referrers.
# Prints "pkg <name> <version>" per package, then "digest <sha256:...>".
set -euo pipefail
source "$(dirname "$0")/lib.sh"
SPEC=$1; REF=$2
[ -f "$SPEC" ] || { echo "no such spec: $SPEC" >&2; exit 2; }

NS=worf-builds
REGISTRY=registry.worf-system.svc:5000
APKO=cgr.dev/chainguard/apko@sha256:4adeae1b18261171fca695c97accfe96d33bcbce55325315d3fbb3ffe440ad37
ORAS=ghcr.io/oras-project/oras@sha256:6ce045ce069a89934d6666b8b49f9c4c0145201bd6de6dbe2aee267814c55468
name=$(echo "${REF%%:*}" | tr '/' '-')
JOB=build-$name-$(date +%s)

kubectl -n $NS create configmap "$JOB" --from-file=spec.apko.yaml="$SPEC" \
  --dry-run=client -o yaml | kubectl label --local -f - app.kubernetes.io/part-of=worf -o yaml \
  | kubectl apply -f - >/dev/null

kubectl apply -f - <<EOF
apiVersion: batch/v1
kind: Job
metadata:
  name: $JOB
  namespace: $NS
  labels:
    app.kubernetes.io/part-of: worf
    worf.dev/task: build
spec:
  backoffLimit: 0
  activeDeadlineSeconds: 900
  ttlSecondsAfterFinished: 3600
  template:
    metadata:
      labels:
        app.kubernetes.io/part-of: worf
        worf.dev/task: build
    spec:
      automountServiceAccountToken: false
      restartPolicy: Never
      securityContext:
        runAsNonRoot: true
        runAsUser: 65532
        runAsGroup: 65532
        fsGroup: 65532
        seccompProfile:
          type: RuntimeDefault
      initContainers:
        - name: apko
          image: $APKO
          args:
            - publish
            - /config/spec.apko.yaml
            - $REGISTRY/$REF
            - --cache-dir=/cache
            - --sbom-path=/out
            - --image-refs=/out/refs
          env:
            - { name: HOME, value: /tmp }
          securityContext: &secure
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: true
            capabilities:
              drop: ["ALL"]
          resources:
            requests: { cpu: 250m, memory: 256Mi }
            limits: { memory: 1Gi }
          volumeMounts:
            - { name: config, mountPath: /config, readOnly: true }
            - { name: keys, mountPath: /keys, readOnly: true }
            - { name: cache, mountPath: /cache }
            - { name: tmp, mountPath: /tmp }
            - { name: out, mountPath: /out }
            - &trust
              name: trust
              mountPath: /etc/ssl/certs/ca-certificates.crt
              subPath: ca-certificates.crt
              readOnly: true
      containers:
        - name: attach-sbom
          image: $ORAS
          workingDir: /out
          command: ["/bin/sh", "-euc"]
          args:
            - |
              ref=""
              for r in \$(cat refs); do
                if oras manifest fetch --descriptor "\$r" | grep -q 'image.index'; then ref=\$r; fi
              done
              [ -n "\$ref" ] || { echo "no index in refs" >&2; exit 1; }
              repo=\${ref%@*}
              oras attach --artifact-type application/spdx+json "\$ref" sbom-index.spdx.json:application/spdx+json >/dev/null
              for f in sbom-*.spdx.json; do
                a=\${f#sbom-}; a=\${a%.spdx.json}
                [ "\$a" = index ] && continue
                case \$a in x86_64) p=linux/amd64 ;; aarch64) p=linux/arm64 ;; *) continue ;; esac
                d=\$(oras resolve --platform \$p "\$ref")
                oras attach --artifact-type application/spdx+json "\$repo@\$d" "\$f:application/spdx+json" >/dev/null
              done
              awk -F'"' '/"name":/ {n=\$4} /"versionInfo":/ && n!="" {print "pkg", n, \$4; n=""}' sbom-x86_64.spdx.json | sort -u
              echo "digest \${ref#*@}"
          env:
            - { name: HOME, value: /tmp }
          securityContext: *secure
          resources:
            requests: { cpu: 50m, memory: 64Mi }
            limits: { memory: 256Mi }
          volumeMounts:
            - { name: tmp, mountPath: /tmp }
            - { name: out, mountPath: /out }
            - *trust
      volumes:
        - name: config
          configMap:
            name: $JOB
        - name: keys
          configMap:
            name: worf-apk-keys
        - { name: cache, emptyDir: {} }
        - { name: tmp, emptyDir: {} }
        - { name: out, emptyDir: {} }
        - name: trust
          configMap:
            name: worf-trust
EOF

if ! wait_job $NS $JOB 900; then
  pod=$(kubectl -n $NS get pods -l job-name=$JOB -o jsonpath='{.items[0].metadata.name}')
  kubectl -n $NS logs "$pod" -c apko 2>&1 | tail -15
  kubectl -n $NS logs "$pod" -c attach-sbom 2>&1 | tail -5
  echo "build failed: job $JOB" >&2; exit 1
fi
kubectl -n $NS delete configmap "$JOB" >/dev/null
kubectl -n $NS logs job/$JOB -c attach-sbom | grep -E "^(pkg|digest) "
