# Building images (manual, pre-P3)

Until the `ImageBuild` controller (P3) exists, each image under `images/<name>/`
is built by a hand-applied Job. Layout:

| File | What it is |
|---|---|
| `images/<name>/<name>.apko.yaml` | The apko spec: packages, user, entrypoint. |
| `images/<name>/build-job.yaml` | Job in `worf-builds`: apko builds + pushes, then oras attaches the SBOMs. |
| `images/<name>/kustomization.yaml` | Turns the spec into ConfigMap `<name>-apko-config` and includes the Job. |

## Run a build

```sh
kubectl -n worf-builds delete job build-python --ignore-not-found   # Jobs are immutable
kubectl apply -k images/python
kubectl -n worf-builds wait job/build-python --for=condition=Complete --timeout=600s
kubectl -n worf-builds logs job/build-python -c apko | tail -1        # pushed digest
kubectl -n worf-builds logs job/build-python -c attach-sbom          # SBOM referrers
```

## How SBOMs are stored (interim)

apko `--sbom-path` writes two SPDX files; the `attach-sbom` step (oras v1.3.0)
stores each in zot as an OCI 1.1 **referrer** of the digest it describes:

| SBOM | Attached to | Contents |
|---|---|---|
| `sbom-index.spdx.json` | the index (what the tag points to) | the per-arch images |
| `sbom-x86_64.spdx.json` | the amd64 manifest | every package + version (what YAR reads) |

apko's `--image-refs` file lists the arch manifest(s) **and** the index in no
promised order, so the script picks the index by media type. (First run took
line 1 and attached both SBOMs to the arch manifest.)

These referrers are **unsigned**; P3.4 swaps oras for a signed `cosign attest`.

Find an image's SBOMs: `GET /v2/<repo>/referrers/<digest>` on the registry.

## Results

| Image | Tag | Index digest | Layer |
|---|---|---|---|
| `worf/python` | `3.14` | `sha256:fbc910299eaf…0a25` | 26 MB; `python-3.14` 3.14.10, `/usr/bin/python3 → python3.14` |
| `worf/python` | `3.14` (2026-11-19, via `apk`) | `sha256:375b8c14d71e…f4f2` | Same packages (`/etc/apk/world` identical). Key from `/keys` (worf-apk-keys), all 31 package requests through `apk` → `apk-wolfi`. |

Rebuilding with no package changes gives the **same digest** and writes nothing
new to the registry PVC, **as long as the spec is unchanged**. apko writes
`/etc/apk/repositories` and `/etc/apko.json` into the image, so changing the
repository URL or keyring path changes the digest even with identical
packages (seen when switching to the `apk` frontend).
