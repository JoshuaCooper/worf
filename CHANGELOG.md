# Changelog

## v0.1.0 (2026-12-15)

First release: WORF Phase 2 plus a one-command install.

### Added

- `make install` / `uninstall` / `demo` / `demo-patch` / `test` / `lint` / `bundle`
- PKI: cert-manager root CA, `worf-ca` issuer, `worf-trust` bundle (WORF root only)
- zot registry over HTTPS with SBOM referrers
- `apk` frontend (HTTPS) routing `/wolfi/` and `/worf/`; refuses `*.pub`
- `apk-wolfi` caching proxy for packages.wolfi.dev
- `apk-worf` origin for your own packages, on a plain PVC
- `hack/publish.sh`: re-sign packages with the WORF key, merge and sign the index
- `hack/build.sh`: apko build in-cluster, push, attach SPDX SBOMs
- Per-cluster WORF signing key; `worf-apk-keys` generated at install
- NetworkPolicies: default deny in `worf-system`, `worf-builds`, `worf-packages`
- Pod Security `restricted` on every WORF namespace

### Known limits

- Signing key lives in the same cluster; SBOMs and images are unsigned
- Registry has no authentication
- Nodes don't trust the WORF CA yet
