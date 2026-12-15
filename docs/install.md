# Installing WORF v0.1

## Prerequisites

- Kubernetes 1.33+ with a **default StorageClass**
- A CNI that **enforces NetworkPolicy** (Cilium, Calico; not kindnet)
- Nodes that can pull from `cgr.dev`, `ghcr.io`, `quay.io` (cert-manager)
- Nodes with **x86-64-v2 or newer** CPUs (Wolfi binaries need it)
- On your machine: `kubectl` 1.33+, `make`, `openssl`, `bash`

## Install

```sh
make install                  # OVERLAY=homelab by default
make install OVERLAY=local    # minikube
```

Steps, in order:

1. cert-manager v1.21.3
2. trust-manager v0.26.0
3. WORF PKI: root CA, `worf-ca` issuer, `worf-trust` bundle
4. WORF components (`deploy/overlays/<overlay>`)
5. `worf-apk-keys`: the Wolfi key + **this cluster's** WORF public key

Re-running `make install` is safe.

## Try it

```sh
make demo         # publish hello-worf 0.1.0, build worf/hello-worf:demo
make demo-patch   # publish 0.1.1, rebuild, show the new digest
make test         # packages only via WORF; internet blocked for builds
```

## Publish your own packages

Build with melange anywhere (any signing key), then:

```sh
hack/publish.sh path/to/*.apk
```

- Packages are re-signed with the cluster's WORF key
- The index is merged and signed, and replaced last
- Pin them in apko specs as `name@worf` (see `demo/hello-worf.apko.yaml`)

## Build an image

```sh
hack/build.sh path/to/spec.apko.yaml worf/<name>:<tag>
```

- Runs apko in `worf-builds` (no internet)
- Pushes to `registry.worf-system.svc:5000`
- Attaches SPDX SBOMs as OCI referrers

## Uninstall

```sh
make uninstall        # WORF only: namespaces, data, PKI
make uninstall-all    # also trust-manager and cert-manager
```

`uninstall` deletes the registry and package data.

## Architecture

```mermaid
flowchart LR
  subgraph builds[worf-builds]
    B[apko build Job]
  end
  subgraph system[worf-system]
    F[apk frontend<br/>HTTPS]
    W[apk-wolfi<br/>cache]
    R[(zot registry)]
  end
  subgraph packages[worf-packages]
    O[apk-worf<br/>origin]
    P[publish Job<br/>signing key]
    D[(apk-worf-data)]
  end
  B -- /wolfi/ /worf/ --> F
  F --> W --> I((packages.wolfi.dev))
  F --> O --> D
  P --> D
  B -- push + SBOM --> R
```

## Troubleshooting

| Symptom | Check |
|---|---|
| Build: `no signature with known key` | `make keys`, then rebuild |
| Pods stuck `ContainerCreating` on `worf-apk-keys` | `make keys` |
| Publish: `another publish is running` | `kubectl -n worf-packages get jobs` |
| Wolfi binaries crash (`illegal instruction`) | Node CPU is x86-64-v1 |
| Build pods reach the internet | CNI doesn't enforce NetworkPolicy |

## Known limits (v0.1)

- The WORF signing key is minted by cert-manager in the same cluster
- SBOMs are attached but not signed; images are not signed
- The registry has no authentication
- Nodes don't trust the WORF CA yet, so pods can't run WORF images from zot
- One architecture per publish (`--arch`, default x86_64)
