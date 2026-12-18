# Robust Virtual Tour Builder

[![The Lythwood demo tour, opened in the lounge](docs/images/tour-hero.jpg)](https://tobleron.github.io/robust-virtual-tour-builder/demo/lythwood-tour.html)

**Walk a real tour:** [open the demo in your browser](https://tobleron.github.io/robust-virtual-tour-builder/demo/lythwood-tour.html) or [open the same file from this repo](docs/demo/lythwood-tour.html). Four rooms, one HTML file, works offline.

![CI](https://github.com/tobleron/robust-virtual-tour-builder/actions/workflows/ci.yml/badge.svg?branch=main)
![License](https://img.shields.io/badge/License-AGPL_v3-blue.svg)
![GitHub Stars](https://img.shields.io/github/stars/tobleron/robust-virtual-tour-builder)

<!-- METADATA_START -->
**Version:** 5.4.1 (Build 0)  
**Directing Developer:** Arto Kalishian  
**Release Date:** December 6, 2026  
**Status:** Commercial Ready
<!-- METADATA_END -->

Robust Virtual Tour Builder is an open source local-first web app for creating, exporting, and delivering interactive 360 virtual tours.

It is built first for real estate brokers, solo operators, and small teams who want to turn panoramic photo shoots into client-ready web tours without depending on a heavy hosted editor.

The stable adopter path is the `main` branch.

Quick links:
- [Try it](#try-it)
- [How to use it](#how-to-use-it)
- [Insta360 quick start](#insta360-quick-start)
- [Docker quick start](#docker-quick-start)
- [Stable setup](#stable-setup)
- [Donations & maintenance](#donations--maintenance)
- [Developer guide](#development--contribution-guide)

## What This App Is

The builder is where you author scenes, hotspots, floors, labels, exports, and project state. It runs on your local machine by default.

In plain terms, you can use it to:
- build interactive real estate virtual tours from 360 photos
- organize scenes, floors, hotspots, labels, and navigation
- export a tour package whose standalone build is one self-contained HTML file
- generate teaser/video content from the same project

## Who This Is For

This project is especially suited for:
- **individual real estate brokers** who want to create web-based virtual tours for customers
- freelance or solo operators who prefer to keep project authoring local
- brokers who want tour authoring and promo teaser generation in one workflow
- brokerages or teams evaluating a self-hosted tour-building stack

Typical workflow:
- shoot 360 photos, for example with an **Insta360** workflow
- build and direct the tour locally
- export a tour package for delivery
- generate promotional **WebM** teaser/video content from the same material

## Coming from Matterport?

If you have been paying per space to host tours, here is the difference in plain terms:

- **One HTML file you host yourself.** The tour is a file, not a subscription. Put it on any web host, or send it to the client and let them open it.
- **No per-space fee.** You are not billed per tour, per room, or per view.
- **Your own 360 photos.** Any camera that exports a stitched equirectangular JPG works, including an Insta360.
- **Export and send.** Build the tour locally, export it, and hand it over. The file keeps working with no account and no connection.

The [demo tour](docs/demo/lythwood-tour.html) is exactly what a client receives.

## Free For Individual Brokers

Robust Virtual Tour Builder is completely free for **individual real estate brokers**, including commercial use for their own work.

If you are a **commercial brokerage, larger team, or implementation partner** that needs support, custom rollout help, or separate commercial terms, contact directly.

If the project helps you, the most useful support is:
- use it in real work
- share it with other brokers
- star the repository
- donate if you want to help sustain maintenance

## See It

A tour is one HTML file. This is a real four-room tour built from four 360 photos, opened straight from disk with no server and no network:

[![The Lythwood demo tour opened on the terrace](docs/images/tour-terrace.jpg)](docs/demo/lythwood-tour.html)

- [Open the demo tour](docs/demo/lythwood-tour.html) (in the repo, works offline)
- [Open it on the web](https://tobleron.github.io/robust-virtual-tour-builder/demo/lythwood-tour.html)

The glass panel on the left is the tour's own control surface: looking mode, manual, semi-auto and auto navigation, and the room shortcuts. Every hotspot sits on a door or a gateway, so the tour is walked the way a person walks the house. The terrace leads into the lounge, the lounge into the bedroom, the bedroom back to the lounge, and the terrace gateway out to the field.

| Lounge | Bedroom | Back in the lounge |
| --- | --- | --- |
| ![Lounge with a hotspot on the door](docs/images/tour-lounge.jpg) | ![Bedroom with a hotspot on the door](docs/images/tour-bedroom.jpg) | ![Returned to the lounge](docs/images/tour-lounge-return.jpg) |

### Building it

The editor is where the tour is made. Scenes are listed by room name, the room name tag sits at the top of the view, and a hotspot is placed by clicking the doorway it leads to:

![Editor with a hotspot tag on a doorway](docs/images/editor-hotspot.jpg)

### Exporting it

Publishing asks which package you want. With **Standalone HTML** on and **Web Package** off you get a ZIP containing `desktop/index.html`, one self-contained file with the panorama player and the images inlined, which you host or send on its own:

![Publish dialog with the package options](docs/images/editor-publish.jpg)

Exporting a four-scene tour takes about two and a half minutes on a laptop, and the progress dialog sits at 75% for most of that while the package is built. That is normal, not a hang.

Tutorial video:
- [YouTube walkthrough](https://www.youtube.com/watch?v=vs6D9xw4wZA)

Note:
- this demo link is public for evaluation only and may stop working after a limited time

## How to Use It

The simplest path is:

1. Install and start the local builder from the `main` branch.
2. Complete the first-time owner setup in the browser.
3. Upload panoramic scenes, organize floors/scenes, and add navigation hotspots.
4. Export the tour package and host it wherever you like. The ZIP contains `desktop/index.html`, a single self-contained file you can host or send on its own.
5. Optionally generate promotional teaser/video output from the same project.

## Insta360 Quick Start

Got an Insta360 camera (X3, X4, ONE X2, ONE RS 1-inch 360 and similar)? Here is the path from camera to client-ready tour:

1. **Shoot** each room or viewpoint in 360 photo mode. Keep the camera at a steady height, usually eye level or slightly above.
2. **Export** each photo as a stitched **equirectangular JPG** (a flat 2:1 panorama) from the Insta360 app or Insta360 Studio. Raw dual-fisheye `.insp` files need to be exported first.
3. **Set up the builder** with the [Stable Setup](#stable-setup) steps below.
4. **Upload** the JPG files as scenes. The builder accepts JPG, PNG and WebP.
5. **Link scenes** with hotspots, group them by floor, and add labels.
6. **Export** the tour package, and share it with your client. `desktop/index.html` inside it is the single file you can send.

### Tested hardware

The workflow is tested with the **Insta360 X3**. Newer models give equivalent or better source images and need no different steps, and an older camera is fine as long as it exports a stitched equirectangular JPG, which is the format the builder expects.

**Output format.** Uploads become **WebP** at three sizes, 4K, 2K and HD, when a tour is built. That is what keeps a tour package small enough to send to a client, and it is why the JPG you upload can stay at full camera quality.

Tips:
- Use the highest quality export your camera offers. The builder converts and resizes on upload, so the detail is there when a client opens the tour full screen.
- Name files in walking order (`01-entrance.jpg`, `02-living-room.jpg`) so scenes stay organized.
- Something not working with your camera's files? [Open an issue](https://github.com/tobleron/robust-virtual-tour-builder/issues/new/choose) with your camera model and export settings.

## Docker Quick Start

If you would rather not build the app locally, run the published container image. You need Docker with the Compose plugin, and nothing else.

```bash
git clone https://github.com/tobleron/robust-virtual-tour-builder.git
cd robust-virtual-tour-builder
printf 'JWT_SECRET=%s\nSESSION_KEY=%s\n' "$(openssl rand -hex 32)" "$(openssl rand -hex 32)" > .env
docker compose up -d
```

Open `http://localhost:8080`. A fresh install has no owner yet, so every page redirects to `/setup`, where you create the first account.

Notes:
- `JWT_SECRET` and `SESSION_KEY` are required. The server refuses to start in production without them, so keep the `.env` you generated.
- The compose file follows `latest`. Set `VTB_VERSION=v5.4.1` in `.env` to hold a release, or replace `image:` with a digest reference to pin exactly. Tags and digests are listed in [container-image.md](docs/operations/container-image.md).
- The `vtb-data` volume holds the database and every uploaded photo. That volume is the instance, so back it up as [backup-restore.md](docs/operations/backup-restore.md) describes.
- Do not publish the container port straight to the internet. `/metrics` has no authentication, so put a reverse proxy in front of it.

The full operator path, covering every variable, bind mounts, upgrades, health checks and troubleshooting, is in [docs/operations/container-deployment.md](docs/operations/container-deployment.md).

## Stable Setup

Use this if you want the repo to behave like the product, not like a dev sandbox.

### First Run

Clone the repo and stay on `main`, then run the setup script for your OS.

macOS / Linux:

```bash
./scripts/setup-local-builder.sh
```

Windows PowerShell:

```powershell
./scripts/setup-local-builder.ps1
```

What this does:
- installs missing local prerequisites through the supported package manager when possible
- generates `config/builder.runtime.toml` with ready-to-run defaults
- generates `backend/.env.local-builder` with local secrets if needed
- builds the frontend and backend for production
- starts the builder as a **single server** on one host and port

Open:

```text
http://127.0.0.1:8080
```

### Daily Start

After first setup:

```bash
npm run start
```

Stable launcher behavior:
- expects the repo to run from `main`
- auto-switches to `main` only when the worktree is clean
- stops with guidance if branch switching would affect uncommitted work
- preserves incremental backend release builds
- serves both the UI and API from the same origin
- automatically moves to the next free local port if the configured port is already occupied

### Runtime Config

Stable runtime settings live in:
- `config/builder.runtime.toml`
- `backend/.env.local-builder`

Default generated runtime config:

```toml
[app]
surface = "builder"
profile = "local"

[server]
host = "127.0.0.1"
port = 8080

[public]
base_url = "http://127.0.0.1:8080"
```

For VPS-oriented builder hosting, edit:
- `profile`
- `host`
- `port`
- `base_url`

When `profile = "vps"` and no owner account exists yet, the launcher prints a one-time setup URL for the first admin.

### Local Recovery

On local installs:
- visit `/local-reset` to restart first-time setup
- auth-only reset preserves local projects by default
- full reset is opt-in and wipes local project data

Full setup details: [docs/operations/local-builder-setup.md](docs/operations/local-builder-setup.md)

## Donations & Maintenance

This project is maintained solo by **Arto Kalishian**. If it is useful to your work, sharing it and helping more brokers discover it is already meaningful support.

Financial support helps cover maintenance time, hosting, tooling, and continued improvements for the open-source builder.

Preferred channels:
- **PayPal:** `arto.eg@gmail.com`
- **Bitcoin (BTC):** `bc1q5z7lajjcj2p729w2znekr8yqfds8vys8rn6cun`
- **Litecoin (LTC):** `ltc1qv94sxtpjtylu2fc5qu3rx9245has83p2a4zjdq`
- **Monero (XMR):** `89HKiL5Gb9KWvpJxtwEciKYBBzSkpT6MxEi4hirE5ZRV9hCqeoUk4BDY11pjuE4wpvNZCANJmk13WHmpKZckTiJj5W3yQm8`
- **Ethereum (ETH):** `0xEb046A1434Fe8AB3c5AAf10AA68Cc4DAB7038acc`
- **Solana (SOL):** `Cu4CxpSwGG9pw2fNMuboGouC3A3USBJ6mfaUX6W9uPtD`

## Why This Project

- **Local-first editing:** keep working project state on your machine by default
- **Single-server stable runtime:** the stable builder path serves UI and API from one origin
- **Structured authoring model:** scenes, floors, hotspots, traversal, and publishing are all part of one workflow
- **Typed architecture:** ReScript frontend and Rust backend reduce whole classes of runtime mistakes

## What The App Does

### Builder
- import panoramic scenes and project packages
- manage scenes, floors, labels, hotspots, traversal, and tagging
- export self-contained tours
- support teaser/video workflows and publish-ready packaging

### Reliability Layer
- track long-running operations through a unified lifecycle
- preserve local state with recovery-oriented persistence
- supervise navigation with structured cancellation and retry semantics
- support first-run setup and local auth reset flows

## Minimal Workflow

```text
Shoot 360 photos (e.g. Insta360)
        ↓
Upload scenes into the local builder
        ↓
Organize floors / scenes / labels
        ↓
Direct the virtual tour with hotspots and traversal
        ↓
Export tour ZIP package
        ↓
Share the exported tour with customers
```

Optional parallel output:

```text
Same tour project
        ↓
Run teaser / video workflow
        ↓
Generate promotional WebM content
```

## Current Feature Areas

- **Scene authoring:** floor-aware scene organization, hotspot editing, linking, labeling, and traversal logic
- **Viewer runtime:** dual-viewer transition architecture, hotspot overlays, navigation feedback, and simulation support
- **Project IO:** local persistence, dashboard reopen flows, package import/export, and resumable upload pathways
- **Publishing:** export packaging for customer delivery
- **Media tooling:** image processing, EXIF analysis, thumbnails, geocoding support, FFmpeg-backed teaser/video paths
- **Ops/security:** auth flows, rate limiting, session handling, release guards, and health endpoints

## Recommended Product Shape

For most adopters, the practical setup is:
- run the **builder locally**
- keep editable project state local
- export finished tours and host them wherever you like

The repo also supports VPS-oriented builder hosting through runtime config, but the local-first builder remains the default recommendation.

## Architecture Snapshot

Core stack:
- **Frontend:** ReScript v12, React 19, Rsbuild, Tailwind CSS 4
- **Backend:** Rust, Actix-web, SQLx, SQLite
- **Testing:** Vitest and Playwright

Core patterns:
- centralized reducer architecture on the frontend
- FSM-driven navigation and application lifecycle
- dual-viewer scene transition system
- local-first persistence and recovery layers
- service-oriented Rust backend with project, media, and auth boundaries

Key references:
- [MAP.md](MAP.md)
- [DATA_FLOW.md](DATA_FLOW.md)
- [docs/architecture/overview.md](docs/architecture/overview.md)
- [docs/project/mechanics.md](docs/project/mechanics.md)

## Documentation Map

Start here depending on intent:
- **Stable setup / hosting:** [docs/operations/local-builder-setup.md](docs/operations/local-builder-setup.md), [docs/operations/deployment.md](docs/operations/deployment.md)
- **Container:** [docs/operations/container-deployment.md](docs/operations/container-deployment.md), [docs/operations/container-image.md](docs/operations/container-image.md), [docs/operations/monitoring.md](docs/operations/monitoring.md)
- **Architecture:** [docs/architecture/INDEX.md](docs/architecture/INDEX.md)
- **Project behavior:** [docs/project/INDEX.md](docs/project/INDEX.md)
- **Security / auth / licensing:** [docs/security/INDEX.md](docs/security/INDEX.md)
- **API reference:** [docs/api/INDEX.md](docs/api/INDEX.md)
- **Docs root:** [docs/INDEX.md](docs/INDEX.md)
- **Development & contributions:** [DEVELOPERS_README.md](DEVELOPERS_README.md)

## Development & Contribution Guide

Start with [CONTRIBUTING.md](CONTRIBUTING.md) for the path from a fresh clone to a merged pull request, then [DEVELOPERS_README.md](DEVELOPERS_README.md) for setup, tooling and `_dev-system` guidance.

## License

This project uses a dual-license model:
- **AGPL v3** for users comfortable with AGPL compliance
- **Commercial terms** for proprietary or separately contracted use

Start here:
- [docs/security/licensing.md](docs/security/licensing.md)
- [LICENSE](LICENSE)
- [LICENSE_COMMERCIAL](LICENSE_COMMERCIAL)

## Contact

Maintained by **Arto Kalishian**, the original developer of Robust Virtual Tour Builder.

- Email: `arto.eg@gmail.com`
- Phone / WhatsApp: `+201005684094`
- Website: `https://www.robust-vtb.com`
- GitHub Issues: use the repo issue tracker for bugs and setup problems
- Commercial / implementation inquiries: contact directly by email
