# The container image

Every push to `main` builds the image and publishes it to GitHub Container Registry. Pull requests build it too, without publishing, so a Dockerfile or manifest change fails before the merge instead of after.

```
docker pull ghcr.io/tobleron/robust-virtual-tour-builder:latest
```

The image is **public**: anyone can pull it without credentials.

## Tags

| Tag | What it points at |
|---|---|
| `latest` | The newest build from `main` |
| `v<version>` | The version in `package.json` at that commit, for example `v5.4.0` |
| `sha-<short>` | That exact commit. Pin this if you need a reproducible pull |
| `v<tag>` | A release tag, when a `v*` tag is pushed |

`latest` and `v<version>` move; `sha-<short>` never does.

## Provenance and SBOM

Each published image carries a signed build provenance attestation (`provenance: mode=max`) and an SBOM, both attached as OCI referrers. To check what a digest was built from:

```
docker buildx imagetools inspect ghcr.io/tobleron/robust-virtual-tour-builder:latest
gh attestation verify oci://ghcr.io/tobleron/robust-virtual-tour-builder:latest --repo tobleron/robust-virtual-tour-builder
```

## Visibility

A GHCR package keeps its own visibility setting; it does not inherit the repository's. The workflow sets the package public after each publish and continues with a warning if the token cannot do it. If a pull ever asks for credentials, set the package to public once under the package's settings on GitHub.

## What the image contains

The builder frontend, the Rust backend binary, and `ffmpeg` for video export. It runs as a non-root user (uid 10001) and answers `/health` for liveness and `/api/health` for readiness.
