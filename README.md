# WORF

Build container images from Wolfi packages **and your own signed packages**, inside your own Kubernetes cluster.

![WORF demo: install, build, patch](assets/worf-demo.gif)

- Builds run in-cluster with apko, with **no internet**
- Packages come through WORF's own APK frontend: a Wolfi cache plus your `@worf` repo
- Your packages are re-signed with a per-cluster WORF key
- Images land in an in-cluster registry with SBOMs attached
- Patch a package, rebuild, get a new digest: `make demo-patch`

## Quickstart

```sh
make install OVERLAY=local   # or homelab
make demo
make demo-patch
make test
```

Prerequisites, publishing, troubleshooting: [docs/install.md](docs/install.md)

## Status

v0.1: see [CHANGELOG.md](CHANGELOG.md) and the known limits in the install guide.

## More

- Install guide: [docs/install.md](docs/install.md)
- Building images by hand: [docs/builds.md](docs/builds.md)
- Why the manifests look the way they do: [docs/manifest-notes.md](docs/manifest-notes.md)
