# Manifest notes

Explanations moved out of the manifests (2026-12-04). Grouped by file.

## `deploy/base/apk-keys/kustomization.yaml`

```
APK signing public keys that builds trust, as ConfigMap `worf-apk-keys`.
Build pods mount it at /keys and specs use local keyring paths:
keyring: [/keys/wolfi-signing.rsa.pub]

File names MUST match the upstream key name exactly: apk finds the key for
an index by the name in its `.SIGN.RSA256.<name>` entry.
Adding or changing a key here is a security decision: verify it from two
sources and against the upstream index signature.
WORF's own key (deploy/base/apk-signing)
Fixed name: build Jobs in other kustomizations reference it directly.
```

## `deploy/base/apk-signing/certificate.yaml`

```
WORF APK signing key (lab path: minted by cert-manager, see p2.md).
apk trusts a public KEY, not a CA, so the key must never change:
rotationPolicy Never keeps it across cert renewals.
```

## `deploy/base/apk-wolfi/deployment.yaml`

```
apk-wolfi: caching backend for packages.wolfi.dev (see nginx.conf).
One replica: the cache PVC is ReadWriteOnce, so Recreate (not
RollingUpdate) avoids two pods fighting over it during an update.
Let in-flight package downloads (up to 3.8 GB) finish on shutdown.
cgr.dev/chainguard/nginx:latest as of 2026-11-18 (public, free tier)
Same as the image's default command, but pointed at our config
directory (mounted whole, not subPath, so nothing is hidden).
```

## `deploy/base/apk-wolfi/kustomization.yaml`

```
No namespace here: each file states its own, an overlay may override.
Hash suffix kept on purpose: editing nginx.conf changes the ConfigMap
name, which changes the pod template and rolls nginx with the new config.
```

## `deploy/base/apk-wolfi/pvc.yaml`

```
Cache storage for apk-wolfi (caching backend for packages.wolfi.dev).
Holds downloaded .apk files and APKINDEX copies so a pod restart doesn't
re-download everything. Losing it is harmless (it's a cache), just slower
until it refills.
```

## `deploy/base/apk-wolfi/service.yaml`

```
Internal address of the Wolfi cache: http://apk-wolfi.worf-system.svc:8080
Plain HTTP; only the `apk` frontend should call it (NetworkPolicy, later).
Builds never use this directly: they go through https://apk.worf-system.svc.
```

## `deploy/base/apk/certificate.yaml`

```
TLS cert for the `apk` frontend, the one address builds use for packages:
https://apk.worf-system.svc:8443/{wolfi,chainguard,worf}/...
Same settings as the registry cert: 90 days, renew 15 days early, new key
each time. nginx does NOT reload certs on its own; nginx.conf uses a
variable in ssl_certificate so the files are re-read on every handshake,
and the Secret is mounted as a directory so the kubelet updates them.
90 days
15 days
```

## `deploy/base/apk/deployment.yaml`

```
apk: frontend for all APK sources (see nginx.conf). Stateless (no cache,
no PVC), so it runs 2 replicas and updates with a normal rolling update:
builds keep getting packages while one pod restarts.
Let in-flight package downloads finish on shutdown.
cgr.dev/chainguard/nginx:latest as of 2026-11-18 (public, free tier)
Whole Secret as a directory (not subPath) so cert renewals
appear in the running pod.
```

## `deploy/base/apk/kustomization.yaml`

```
No namespace here: each file states its own, an overlay may override.
Hash suffix kept: editing nginx.conf rolls the pods with the new config.
```

## `deploy/base/apk/service.yaml`

```
The one address builds use for packages:
https://apk.worf-system.svc:8443/{wolfi,chainguard,worf}/...
Trusted via the WORF CA in the worf-trust bundle.
```

## `deploy/base/apko-smoke/hello.apko.yaml`

```
Minimal image spec used to prove apko runs inside the cluster.
Key is mounted from ConfigMap worf-apk-keys (never fetched by URL);
packages come through the in-cluster apk frontend (cache: apk-wolfi).
```

## `deploy/base/apko-smoke/job.yaml`

```
Smoke test: run `apko publish` inside the cluster under Pod Security
"restricted" and push the result to the in-cluster registry.
APK signing keys
Distroless trust pattern: replace the image's system CA file
with the worf-trust bundle (WORF root CA only).
deploy/base/apk-keys
```

## `deploy/base/apko-smoke/kustomization.yaml`

```
No `namespace:` here on purpose: each resource sets worf-builds itself.
```

## `deploy/base/cert-manager/kustomization.yaml`

```
cert-manager, pinned to a release. Installs into its own `cert-manager`
namespace. Apply this BEFORE anything that uses Certificate/Issuer kinds.
To upgrade: change the version in the URL and re-apply.
```

## `deploy/base/namespace/namespace.yaml`

```
Build workloads (apko Jobs) are kept apart from WORF's long-running
services so they can get their own NetworkPolicy, quotas and RBAC scope.
melange package builds. Must be PSS privileged: bubblewrap needs
SYS_ADMIN (inside a user namespace) and unconfined seccomp/AppArmor.
```

## `deploy/base/networkpolicy/worf-builds.yaml`

```
Build pods (apko Jobs) get no internet and no inbound traffic. They may
only resolve names and reach the two in-cluster services a build needs:
apk       worf-system :8443   packages (frontend -> per-source backends)
registry  worf-system :5000   push images + SBOM referrers

Policies are additive: the default-deny selects every pod and allows
nothing; the allow policy then opens exactly these paths. Ports are the
POD (container) ports, not Service ports: Cilium checks after the
Service address is translated to a pod.

Namespaces are matched by the automatic kubernetes.io/metadata.name
label. An overlay that renames worf-system must patch these selectors.
DNS (kube-dns / CoreDNS)
APK frontend
Registry
```

## `deploy/base/networkpolicy/worf-system.yaml`

```
worf-system: default deny, then one allow policy per component.

worf-builds --8443--> apk --8080--> apk-wolfi --443--> internet
worf-builds --5000--> registry

Only caches (worf.dev/apk-role: cache) get internet egress, and only on
443 to public addresses (private ranges excluded so a cache can't be used
to reach the LAN). Ports are POD ports. Namespaces are matched by the
automatic kubernetes.io/metadata.name label.

Kubelet probes come from the node itself, which Cilium allows by default
even under default-deny (verified when this was applied).

Not covered yet: anything outside worf-builds pulling from the registry
(nodes' containerd, CI, browsers). Each gets its own ingress rule when
it exists.
Every worf-system pod may resolve names (nginx re-resolves upstreams
through kube-dns).
apk frontend: builds in, backends out.
Any APK backend (cache or origin), so new sources need no policy change.
APK caches: only the frontend in; only public HTTPS out.
Registry: builds push; nothing out (beyond DNS).
```

## `deploy/base/pki/kustomization.yaml`

```
WORF PKI. Requires cert-manager (deploy/base/cert-manager) and
trust-manager (deploy/base/trust-manager) to be installed first.
No `namespace:` here: each file sets its own.
```

## `deploy/base/pki/root-ca.yaml`

```
The WORF root CA. Self-signed by the bootstrap issuer; its key pair is
stored in Secret `worf-root-ca` (cert-manager namespace) and used by the
`worf-ca` ClusterIssuer to sign every WORF leaf certificate.
10 years
renew 30 days before expiry
Keep the same key when the root renews, so certificates it already
signed (and every trust bundle holding it) stay valid.
```

## `deploy/base/pki/rotation-test.yaml`

```
Throwaway cert that proves leaf rotation works (P1.2).
NOT part of the pki kustomization; apply and delete by hand:
kubectl apply  -f deploy/base/pki/rotation-test.yaml
kubectl delete -f deploy/base/pki/rotation-test.yaml

duration 1h is cert-manager's minimum. renewBefore 55m means cert-manager
renews it ~5 minutes after issue, so the test takes minutes, not hours.
```

## `deploy/base/pki/selfsigned-issuer.yaml`

```
Bootstrap issuer: its only job is to self-sign the WORF root CA
(root-ca.yaml). Nothing else should reference it; leaf certificates
come from the `worf-ca` ClusterIssuer.
```

## `deploy/base/pki/trust-bundle.yaml`

```
Trust bundle: the CAs WORF pods should trust, distributed by trust-manager.

Source (read from the cert-manager namespace):
- the WORF root CA ONLY (registry, apk frontend, other worf-ca certs)

No public CAs (useDefaultCAs removed 2026-11-19): build pods have no
internet (NetworkPolicy) and every service they call has a worf-ca cert.
A pod using this bundle that tries a public HTTPS site fails with an
"unknown authority" error, a second layer behind the NetworkPolicy.
If a pod ever needs public CAs, give it a separate Bundle; don't widen
this one.

Target: trust-manager writes ConfigMap `worf-trust` with key
`ca-certificates.crt` into every namespace labelled worf.dev/trust=true,
and keeps it updated if the source changes.
```

## `deploy/base/pki/worf-ca-issuer.yaml`

```
`worf-ca`: the issuer every WORF component uses for its TLS certificate.
A ClusterIssuer, so Certificates in any namespace can reference it. It signs
with the root CA key from Secret `worf-root-ca`, which cert-manager reads
from its own namespace (the "cluster resource namespace").
```

## `deploy/base/registry/certificate.yaml`

```
TLS certificate for the registry, signed by the `worf-ca` ClusterIssuer.
cert-manager writes it to Secret `registry-tls` (tls.crt, tls.key, ca.crt)
and renews it automatically before it expires.
```

## `deploy/base/registry/deployment.yaml`

```
zot v2.1.17 (upstream image; to be replaced by a WORF-built image later)
Our config replaces the image's built-in /etc/zot/config.json.
Cert + key from the registry-tls Certificate (certificate.yaml).
```

## `deploy/base/trust-manager/kustomization.yaml`

```
trust-manager, rendered from its Helm chart (only distributed as a chart).
Requires cert-manager (its webhook cert comes from cert-manager).
Upgrade: re-render with the command at the top of the generated file,
update the filename/version below, and re-apply.
```

## `deploy/components/apk-store-garage/garage.yaml`

```
Garage: object store behind apk-worf. One node, one PVC.
StatefulSet, not Deployment: never two pods on the same sqlite DB.
dxflrs/garage:v2.6.0 (upstream; no free Chainguard image)
fsGroup makes Secret files group-readable (0440); Garage wants 0600.
TCP, not /health: unhealthy until the bootstrap Job sets a layout.
http://garage.worf-system.svc: S3 :3900 (publish), web :3902 (apk-worf reads), admin :3903 (bootstrap).
```

## `deploy/overlays/local/kustomization.yaml`

```
minikube dev cluster. Same components as the homelab overlay.
```

## `images/python/build-job.yaml`

```
Builds images/python/python.apko.yaml and pushes it to the in-cluster
registry as worf/python:3.14, then attaches its SBOMs to the pushed digests.

Two steps share one emptyDir (/out):
1. apko (initContainer): build + push, write SBOMs and the pushed ref.
2. oras: attach each SBOM to its image as an OCI referrer in zot.

The SBOM referrers are UNSIGNED for now; P3.4 replaces step 2 with a
signed `cosign attest`. A Job's pod template can't change: delete the
Job before re-applying.
APK signing keys
v1.3.0
oras refuses absolute file paths
refs lists the per-arch manifest(s) AND the index, in no
promised order: pick the index by its media type.
image-level SBOM -> the multi-arch index
per-arch SBOM (has the package list) -> the amd64 manifest
deploy/base/apk-keys
```

## `images/python/kustomization.yaml`

```
No namespace here: each file states its own, an overlay may override.
```

## `images/python/python.apko.yaml`

```
Minimal Python 3.14 runtime image, built by apko from Wolfi packages.
No shell, no pip: just the interpreter, its standard library, and CA certs.
Key is mounted from ConfigMap worf-apk-keys (never fetched by URL);
packages come through the in-cluster apk frontend (cache: apk-wolfi).
```

## `deploy/base/namespace/namespace.yaml` (label)

```
worf.dev/trust: "true" receives the worf-trust CA bundle (trust-manager)
```
