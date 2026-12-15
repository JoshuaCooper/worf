#!/usr/bin/env bash
# Usage: hack/publish.sh [--arch x86_64] pkg.apk [pkg.apk ...]
# Re-signs the packages with the WORF key, adds them to apk-worf, then
# re-signs and replaces the index (packages first, index last).
set -euo pipefail
source "$(dirname "$0")/lib.sh"

ARCH=x86_64
if [ "${1:-}" = "--arch" ]; then ARCH=$2; shift 2; fi
[ $# -gt 0 ] || { echo "usage: $0 [--arch ARCH] pkg.apk..." >&2; exit 2; }
for f in "$@"; do [ -f "$f" ] || { echo "no such file: $f" >&2; exit 2; }; done

NS=worf-packages
BUSYBOX=cgr.dev/chainguard/busybox@sha256:d384a5f2b5d623cac874d0533fca06ade29325dc57369b72617668c31f5473ef
MELANGE=cgr.dev/chainguard/melange@sha256:3a907ed061c027bace04a7d83730bb004a59e6d4a1cb192f3f2f4cebecd1cefb
JOB=apk-worf-publish-$(date +%s)

if kubectl -n $NS get jobs -l worf.dev/task=publish -o jsonpath='{range .items[*]}{.status.active}{"\n"}{end}' | grep -q '[1-9]'; then
  echo "another publish is running in $NS" >&2; exit 1
fi

names=(); for f in "$@"; do names+=("$(basename "$f")"); done
yaml_list() { local p=$1; shift; for n in "$@"; do printf '            - %s%s\n' "$p" "$n"; done; }

kubectl apply -f - <<EOF
apiVersion: batch/v1
kind: Job
metadata:
  name: $JOB
  namespace: $NS
  labels:
    app.kubernetes.io/part-of: worf
    worf.dev/task: publish
spec:
  backoffLimit: 0
  activeDeadlineSeconds: 900
  ttlSecondsAfterFinished: 3600
  template:
    metadata:
      labels:
        app.kubernetes.io/part-of: worf
        worf.dev/task: publish
    spec:
      automountServiceAccountToken: false
      restartPolicy: Never
      affinity:
        podAffinity:
          requiredDuringSchedulingIgnoredDuringExecution:
            - topologyKey: kubernetes.io/hostname
              labelSelector:
                matchLabels:
                  app.kubernetes.io/name: apk-worf
      securityContext:
        runAsNonRoot: true
        runAsUser: 65532
        runAsGroup: 65532
        fsGroup: 65532
        seccompProfile:
          type: RuntimeDefault
      initContainers:
        - name: inbox
          image: $BUSYBOX
          command: ["sh", "-c", "i=0; until [ -f /inbox/.ready ]; do i=\$((i+1)); [ \$i -gt 600 ] && exit 1; sleep 1; done"]
          securityContext: &secure
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: true
            capabilities:
              drop: ["ALL"]
          volumeMounts:
            - { name: inbox, mountPath: /inbox }
        - name: sign
          image: $MELANGE
          args:
            - sign
            - --signing-key=/signing/worf-signing.rsa
$(yaml_list /inbox/ "${names[@]}")
          env:
            - { name: HOME, value: /tmp }
          securityContext: *secure
          volumeMounts:
            - { name: inbox, mountPath: /inbox }
            - { name: signing, mountPath: /signing, readOnly: true }
            - { name: tmp, mountPath: /tmp }
        - name: stage
          image: $BUSYBOX
          command: ["sh", "-euc", "mkdir -p /data/$ARCH && cp /inbox/*.apk /data/$ARCH/"]
          securityContext: *secure
          volumeMounts:
            - { name: inbox, mountPath: /inbox }
            - { name: data, mountPath: /data }
        - name: index
          image: $MELANGE
          args:
            - index
            - --merge
            - --source=/data/$ARCH/APKINDEX.tar.gz
            - --output=/data/$ARCH/APKINDEX.tar.gz.new
            - --signing-key=/signing/worf-signing.rsa
            - --arch=$ARCH
$(yaml_list /data/$ARCH/ "${names[@]}")
          env:
            - { name: HOME, value: /tmp }
          securityContext: *secure
          volumeMounts:
            - { name: data, mountPath: /data }
            - { name: signing, mountPath: /signing, readOnly: true }
            - { name: tmp, mountPath: /tmp }
      containers:
        - name: swap-index
          image: $BUSYBOX
          command: ["sh", "-euc", "mv /data/$ARCH/APKINDEX.tar.gz.new /data/$ARCH/APKINDEX.tar.gz && ls -l /data/$ARCH"]
          securityContext: *secure
          volumeMounts:
            - { name: data, mountPath: /data }
      volumes:
        - { name: inbox, emptyDir: {} }
        - { name: tmp, emptyDir: {} }
        - name: data
          persistentVolumeClaim:
            claimName: apk-worf-data
        - name: signing
          secret:
            secretName: worf-apk-signing
            defaultMode: 0400
            items:
              - { key: tls.key, path: worf-signing.rsa }
EOF

pod=""
for _ in $(seq 120); do
  pod=$(kubectl -n $NS get pods -l job-name=$JOB -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
  [ -n "$pod" ] && [ "$(kubectl -n $NS get pod "$pod" -o jsonpath='{.status.initContainerStatuses[0].state.running}')" != "" ] && break
  sleep 1
done
[ -n "$pod" ] || { echo "publish pod did not start" >&2; exit 1; }

for f in "$@"; do kubectl -n $NS cp "$f" "$pod:/inbox/$(basename "$f")" -c inbox; done
kubectl -n $NS exec "$pod" -c inbox -- touch /inbox/.ready

if ! wait_job $NS $JOB 300; then
  for c in sign stage index swap-index; do kubectl -n $NS logs "$pod" -c $c 2>/dev/null | tail -5; done
  echo "publish failed: job $JOB" >&2; exit 1
fi
kubectl -n $NS logs "$pod" -c swap-index
echo "published: ${names[*]}"
