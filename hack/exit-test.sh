#!/usr/bin/env bash
# make test: from a build pod (worf-builds), packages come only through the
# in-cluster apk frontend; the internet is unreachable.
set -euo pipefail
source "$(dirname "$0")/lib.sh"
NS=worf-builds
CURL=cgr.dev/chainguard/curl@sha256:e71cb1ca1c80357397c1d4752521f0961b624f49e1e4b1375333ced458f55b90
APK=https://apk.worf-system.svc:8443

check() {
  local name=$1 want=$2 url=$3 job
  job=exit-test-$name-$(date +%s)
  kubectl apply -f - >/dev/null <<EOF
apiVersion: batch/v1
kind: Job
metadata:
  name: $job
  namespace: $NS
  labels: { app.kubernetes.io/part-of: worf, worf.dev/task: test }
spec:
  backoffLimit: 0
  ttlSecondsAfterFinished: 600
  template:
    metadata:
      labels: { app.kubernetes.io/part-of: worf, worf.dev/task: test }
    spec:
      automountServiceAccountToken: false
      restartPolicy: Never
      securityContext:
        runAsNonRoot: true
        runAsUser: 65532
        seccompProfile: { type: RuntimeDefault }
      containers:
        - name: curl
          image: $CURL
          args: ["-fsS", "-o", "/dev/null", "--max-time", "10", "$url"]
          securityContext:
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: true
            capabilities: { drop: ["ALL"] }
          volumeMounts:
            - name: trust
              mountPath: /etc/ssl/certs/ca-certificates.crt
              subPath: ca-certificates.crt
              readOnly: true
      volumes:
        - name: trust
          configMap: { name: worf-trust }
EOF
  local got=blocked
  wait_job $NS "$job" 60 && got=reachable
  if [ "$got" = "$want" ]; then printf 'PASS  %-20s %s\n' "$name" "$got"; else
    printf 'FAIL  %-20s %s, expected %s\n' "$name" "$got" "$want"; kubectl -n $NS logs "job/$job" 2>&1 | tail -3; return 1; fi
}

rc=0
check wolfi-via-frontend reachable "$APK/wolfi/os/x86_64/APKINDEX.tar.gz" || rc=1
check worf-via-frontend  reachable "$APK/worf/x86_64/APKINDEX.tar.gz"     || rc=1
check pub-keys-refused   blocked "$APK/worf/x86_64/worf-signing.rsa.pub" || rc=1
check direct-internet    blocked "https://packages.wolfi.dev/os/x86_64/APKINDEX.tar.gz" || rc=1
exit $rc
