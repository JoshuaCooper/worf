# Example package repo (annotated)

The layout and rules for a WORF package repo, with every field explained.
A real repo uses the same files without the comments (see `github.com/JoshuaCooper/worf-packages`).

```
defaults.yaml                 repo-wide defaults (profile, archs)
pipelines/                    optional shared melange pipelines (melange --pipeline-dir)
packages/<name>/
  package.melange.yaml        the melange spec
  worf.yaml                   WORF settings: owners, rebuild policy
  patches/, files/            optional, this package only (the dir is melange's --source-dir)
```

Adding a package = adding a directory. One directory per melange spec, named
after the main package; subpackages (`foo-dev`, `foo-doc`) live in the same
spec. Version streams get separate directories (`python-3.13/`, `python-3.14/`).

## How a package is built

1. WORF adds `keyring` + `repositories` to the build **and test**
   environments from the profile. A spec that sets them is rejected.
2. `melange build` once per arch (bubblewrap runner, `worf-packages` namespace).
3. `melange test` in a fresh environment (package installed through apk).
4. Sign with the WORF key, publish to `apk-worf`. Images install it as
   `name@worf`; its dependencies come from the upstream profile.

The signing key and target APK repo belong to WORF, not to this repo.

## When it's built

`rebuild: on-change`: build when the package's directory changed **and**
`version-epoch` is new. Publishing an existing `version-epoch` is refused,
so a rebuild is shipped by bumping `epoch`. apk only upgrades on a higher
version, never because a commit moved.

## Two commits

- **Source commit:** `expected-commit` in the spec (the upstream code).
- **Spec commit:** the commit of this repo, passed by WORF to melange
  (`--git-commit`, `--git-repo-url`) and recorded in the package.
