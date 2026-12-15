# apk-chainguard (STUB, not built yet)

Caching backend for a paying customer's Chainguard APK repository
(`apk.cgr.dev/<org>`), behind the `apk` frontend at `/chainguard/`.
Same shape as `apk-wolfi`, plus credentials. **No manifests yet**; this
directory only records what has to be engineered first (plan story 2.2).

| Item | Value |
|---|---|
| Deployment / Service | `apk-chainguard` (internal; only `apk` may reach it) |
| PVC | `apk-chainguard-cache` |
| Frontend path | `/chainguard/` |
| Repo tag in specs | untagged (it *is* the upstream for the `chainguard` profile) |
| Label | `worf.dev/apk-role: cache` |
| Install | optional Kustomize component, enabled per overlay |

## Decided

- **The proxy holds the credential (option A).** The pull token lives in one
  Secret mounted only into `apk-chainguard`; nginx adds the `Authorization`
  header on upstream requests. Build pods never see it.
- **One upstream per build.** A build uses the `chainguard` profile *or* the
  `wolfi` profile, never both (apk picks the highest version across all
  repos, and Chainguard and Wolfi share package names).
- **Never exposed outside the cluster.** Serving licensed packages to others
  would be redistribution.

## Open engineering questions

1. **Token type and lifetime.** Which Chainguard credential (`chainctl`
   pull token / identity)? How long does it live, and how is it rotated:
   by hand, a CronJob, or an external-secrets operator?
2. **Header injection without a shell.** The token must reach nginx's
   `proxy_set_header Authorization` without being baked into the ConfigMap.
   Options: nginx `env` + `set_by_lua`/njs, an envsubst init step, or a
   small sidecar that renders the config from the Secret.
3. **Who may fetch licensed packages.** Every build reaches them through the
   shared `apk` frontend. Is "only `worf-builds` can reach `apk`" enough,
   or do we need a Cilium L7 rule allowing `/chainguard/` per namespace?
4. **Signing key name.** Read the `.SIGN.RSA256.<name>` entry of the org's
   APKINDEX; the key in `worf-apk-keys` must use exactly that file name.
5. **Multiple orgs.** One backend per org (`apk-chainguard-<org>`), or one
   backend with a path per org?
6. **WORF packages for this profile.** Packages WORF builds against Wolfi may
   not suit Chainguard images. Separate `apk-worf` repo per profile?
7. **Terms.** Confirm caching a licensed repo inside the customer's own
   cluster is within Chainguard's terms.
