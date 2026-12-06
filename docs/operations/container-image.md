# The container image

Every push to `main` builds the image and publishes it to GitHub Container Registry. Pushing a `v*` release tag builds and publishes the release image. Pull requests build it without publishing, so a Dockerfile or manifest change fails before the merge instead of after.

```
docker pull ghcr.io/tobleron/robust-virtual-tour-builder:latest
```

The image is **public**: anyone can pull it without credentials.

## Tags

| Tag | Produced by | Moves? |
|---|---|---|
| `latest` | a push to `main` | Yes, on every `main` build |
| `sha-<short>` | any publish | No, that commit only |
| `v<version>` | a push of a `v*` release tag | No, one release commit |

A version tag is produced from a release tag and from nothing else. Before 5.4.1 the workflow also stamped the `package.json` version onto every `main` build, so `v5.4.0` was rewritten on each merge after the release and ended up on a later commit than the release itself. That is fixed: a `main` build now moves `latest` and its own commit tag only.

## What 5.4.0 looks like, and why 5.4.1 is the first clean pin

| What you want | Pull |
|---|---|
| The exact 5.4.0 release build (commit `b83e7a4`) | `ghcr.io/tobleron/robust-virtual-tour-builder@sha256:4e6bb4cc7318ed057823e955ac55c6b3dea19ca0e12602710836505a3d3d13d7` or `:sha-b83e7a4` |
| The newest build from `main` | `:latest` |
| Whatever `:v5.4.0` currently points at | `@sha256:5848f97b422412c4d8ed8141aafa2b06bcff8213edc3cfb7086109c00dd8d267`, which is commit `891b799` |

`:v5.4.0` and `:latest` both point at the `891b799` build. That build contains everything in the release plus the fixes merged after it, so nothing was rolled back, but the tag is not the release commit. The release commit's own image is still there under `sha-b83e7a4` and by digest. From 5.4.1 onward a `v<version>` tag is created once, by the release tag, and stays on that commit.

## Pinning

Use a moving tag to try the newest build. Pin a digest for anything that has to stay put: a deployment, a bug report, a comparison between two builds.

```
# Try the newest build from main
docker pull ghcr.io/tobleron/robust-virtual-tour-builder:latest

# Pin a release
docker pull ghcr.io/tobleron/robust-virtual-tour-builder:v5.4.1

# Pin exactly, with no tag involved
docker pull ghcr.io/tobleron/robust-virtual-tour-builder@sha256:<digest>
```

A digest cannot be reassigned: a different image always has a different digest, and pushing the same tag again only moves the tag. `sha-<short>` is a commit tag, so it is stable for a given commit, but a digest is the only thing that identifies the bytes you actually ran.

Find a digest for a tag without pulling:

```
docker buildx imagetools inspect ghcr.io/tobleron/robust-virtual-tour-builder:v5.4.1
```

## Provenance and SBOM

Each published image is built with `provenance: mode=max` and `sbom: true`. Both are attached inside the image index as separate `attestation-manifest` entries, so they travel with the digest.

```
# See the platform manifest and the attestation manifest behind a tag
docker buildx imagetools inspect ghcr.io/tobleron/robust-virtual-tour-builder:v5.4.1

# Verify the provenance attestation names this repository and this commit
gh attestation verify oci://ghcr.io/tobleron/robust-virtual-tour-builder:v5.4.1 \
  --repo tobleron/robust-virtual-tour-builder
```

The release notes record the tag, the commit and the digest, so a release can be checked against what was published without trusting this file.

## Visibility

A GHCR package keeps its own visibility setting; it does not inherit the repository's. The workflow sets the package public after each publish and continues with a warning if the token cannot do it. If a pull ever asks for credentials, set the package to public once under the package's settings on GitHub.

## What the image contains

The builder frontend, the Rust backend binary, and `ffmpeg` for video export. It runs as a non-root user (uid 10001) and answers `/health` for liveness and `/api/health` for readiness.
