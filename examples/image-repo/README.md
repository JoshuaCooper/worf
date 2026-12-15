# Example image repo (annotated)

The layout and rules for a WORF image repo, with every field explained.
A real repo uses the same files without the comments (see `github.com/JoshuaCooper/worf-images`).

```
defaults.yaml            repo-wide defaults (profile, prefix, dev variant, accounts, archs)
images/<name>/
  image.apko.yaml        the apko spec: packages, entrypoint, paths, env ...
  worf.yaml              WORF settings: metadata, repository, tags, variants, tests
  README.md              optional
```

Adding an image = adding a directory with those two files.
`metadata.name` in `worf.yaml` must match the directory name.
WORF only reads the repo; changes come in by commit / PR.

## How an image's spec is rendered

1. Start from `spec.apko` in `defaults.yaml`.
2. Each **top-level key** in `image.apko.yaml` **replaces** the default whole
   (no deep merge). What you write is what you get for that key.
3. WORF adds `keyring` and `repositories` from the profile (`wolfi` by
   default). **Don't set them**: a spec that does is rejected.

Example: nginx runs as `nginx:65532`, not `nonroot`, so its
`image.apko.yaml` sets its own `accounts:` and the default is dropped.

**Home directories follow the user:** apko creates `/home/<username>`
(owned by that user, mode 700). The default user gives `/home/nonroot`; an
image with user `nginx` gets `/home/nginx`. If you replace `accounts`, fix
or drop `work-dir` to match.

## Where it lands, tags and variants

- Registry path: `<registry>/<repositoryPrefix>/<repository>`, e.g. `worf/python`.
- `tags` are moving tags (`3.14`), set **only after tests pass**, and they
  follow every rebuild. The exact build is always addressable by digest.
- **dev variant** (on by default): the same packages as the prod build plus
  `apk-tools bash busybox git wget` and the image's `variants.dev.extraPackages`.
  Tagged with `-dev` (`3.14-dev`). Opt out with `variants.dev.enabled: false`.
- `tests` are stubs (`type: always-pass`) for now.
- `aliases`: public images this one can replace (catalog info; unused for now).

## Rebuilds

`rebuild: on-package-update` lets YAR rebuild when a package in the image gets
a newer version. That needs no commit: the same spec resolves to newer
packages. Each build's record (SBOM, source commit, rendered spec) is attached
to its digest in the registry, not committed back.
